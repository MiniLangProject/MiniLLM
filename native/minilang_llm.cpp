#include "minilang_llm.h"
#include "ggml-backend.h"
#include "llama.h"
#include "mtmd.h"
#include "mtmd-helper.h"

#include <algorithm>
#include <chrono>
#include <climits>
#include <cstdio>
#include <cstring>
#include <exception>
#include <cmath>
#include <mutex>
#include <new>
#include <string>
#include <vector>

namespace {

thread_local std::string last_error;
std::once_flag backend_once;

void report_warning_or_error(ggml_log_level level, const char * message, void *) {
    if (level == GGML_LOG_LEVEL_WARN || level == GGML_LOG_LEVEL_ERROR) {
        std::fputs(message, stderr);
    }
}

struct Model {
    std::mutex mutex;
    llama_model * raw = nullptr;
    const llama_vocab * vocab = nullptr;
    ggml_backend_dev_t gpu = nullptr;
    ggml_backend_dev_t selected_devices[2] = {nullptr, nullptr};
    std::string device;
    int64_t gpu_bytes_estimate = 0;
    int32_t sessions = 0;
    mtmd_context * projector = nullptr;
};

struct Session {
    Model * model = nullptr;
    llama_context * context = nullptr;
    llama_sampler * sampler = nullptr;
    llama_batch_ext * batch = nullptr;
    std::string result;
    std::string piece;
    std::string pending_piece;
    std::vector<llama_token> cached_tokens;
    int32_t prompt_tokens = 0;
    int32_t max_tokens = 0;
    int32_t generated_tokens = 0;
    int32_t reused_tokens = 0;
    int32_t timeout_ms = 0;
    int64_t first_token_ms = -1;
    int32_t finish_reason = 0;
    std::chrono::steady_clock::time_point started_at;
    std::chrono::steady_clock::time_point finished_at;
    std::vector<std::string> stop_sequences;
    bool active = false;
    std::vector<std::string> media_paths;
};

int64_t elapsed_ms(const Session * session) {
    const auto end = session->active ? std::chrono::steady_clock::now() : session->finished_at;
    return std::chrono::duration_cast<std::chrono::milliseconds>(end - session->started_at).count();
}

void finish(Session * session, int32_t reason) {
    session->active = false;
    session->finish_reason = reason;
    session->finished_at = std::chrono::steady_clock::now();
}

size_t stop_prefix_suffix(const std::string & value, const std::vector<std::string> & stops) {
    size_t held = 0;
    for (const auto & stop : stops) {
        const auto limit = std::min(value.size(), stop.size() - 1);
        for (size_t size = 1; size <= limit; ++size) {
            if (value.compare(value.size() - size, size, stop, 0, size) == 0) held = std::max(held, size);
        }
    }
    return held;
}

void set_error(const char * message) {
    last_error = message;
}

int32_t copy_text(const std::string & value, char * output, int32_t capacity) {
    if (value.size() > static_cast<size_t>(INT32_MAX)) return -1;
    const auto count = static_cast<int32_t>(value.size());
    if (output == nullptr || capacity < count) return count;
    if (count > 0) std::memcpy(output, value.data(), value.size());
    return count;
}

bool utf8_complete(const std::string & text) {
    size_t i = 0;
    while (i < text.size()) {
        const auto c = static_cast<unsigned char>(text[i]);
        size_t width = c < 0x80 ? 1 : (c & 0xE0) == 0xC0 ? 2 : (c & 0xF0) == 0xE0 ? 3 : (c & 0xF8) == 0xF0 ? 4 : 0;
        if (width == 0 || i + width > text.size()) return false;
        for (size_t j = 1; j < width; ++j) {
            if ((static_cast<unsigned char>(text[i + j]) & 0xC0) != 0x80) return false;
        }
        i += width;
    }
    return true;
}

// Returns 2 while more model tokens are needed, 1 for a visible piece, 0 at
// completion, or -1 for malformed UTF-8. A possible stop prefix stays hidden.
int32_t emit_pending(Session * session, int32_t final_reason) {
    size_t stop_at = std::string::npos;
    for (const auto & stop : session->stop_sequences) {
        const auto position = session->pending_piece.find(stop);
        if (position != std::string::npos) stop_at = std::min(stop_at, position);
    }
    if (stop_at != std::string::npos) {
        session->piece = session->pending_piece.substr(0, stop_at);
        if (!utf8_complete(session->piece)) {
            set_error("stop sequence split a UTF-8 character");
            finish(session, 6);
            return -1;
        }
        session->result += session->piece;
        session->pending_piece.clear();
        finish(session, 3);
        return session->piece.empty() ? 0 : 1;
    }
    size_t count = session->pending_piece.size();
    if (final_reason == 0) count -= stop_prefix_suffix(session->pending_piece, session->stop_sequences);
    while (count > 0 && !utf8_complete(session->pending_piece.substr(0, count))) --count;
    if (final_reason != 0 && count != session->pending_piece.size()) {
        set_error("incomplete UTF-8 output");
        finish(session, 6);
        return -1;
    }
    if (count > 0) {
        session->piece = session->pending_piece.substr(0, count);
        session->result += session->piece;
        session->pending_piece.erase(0, count);
    }
    if (final_reason != 0) finish(session, final_reason);
    if (count > 0) return 1;
    return final_reason != 0 ? 0 : 2;
}

bool add_tokens(Session * session, const llama_token * tokens, int32_t count, llama_pos start, bool output_logits) {
    llama_batch_ext_clear(session->batch);
    for (int32_t i = 0; i < count; ++i) {
        const auto index = llama_batch_ext_add_token(session->batch, 0, tokens[i]);
        const llama_pos position = start + i;
        if (index < 0 || !llama_batch_ext_set_pos(session->batch, index, &position)) {
            set_error("could not add a token to the inference batch");
            return false;
        }
    }
    if (output_logits && !llama_batch_ext_set_output_logits(session->batch, count - 1, true)) {
        set_error("could not request output logits");
        return false;
    }
    if (llama_process(session->context, LLAMA_PROCESS_TYPE_DECODE, session->batch) != 0) {
        set_error("model evaluation failed");
        return false;
    }
    return true;
}

bool eval_media_prompt(Session * session, const char * prompt, int32_t max_tokens) {
    auto * projector = session->model->projector;
    if (!projector) { set_error("media input requires a compatible projector"); return false; }
    struct MediaGuard {
        std::vector<mtmd_helper_bitmap_wrapper> wrappers;
        mtmd_input_chunks * chunks = nullptr;
        ~MediaGuard() {
            if (chunks) mtmd_input_chunks_free(chunks);
            for (auto & wrapper : wrappers) {
                if (wrapper.bitmap) mtmd_bitmap_free(wrapper.bitmap);
                if (wrapper.video_ctx) mtmd_helper_video_free(wrapper.video_ctx);
            }
        }
    } guard;
    std::vector<const mtmd_bitmap *> bitmaps;
    auto options = mtmd_helper_init_opt_default();
    for (const auto & path : session->media_paths) {
        auto wrapper = mtmd_helper_bitmap_init_from_file(projector, path.c_str(), false, options);
        if (!wrapper.bitmap) { set_error("could not read media file"); return false; }
        guard.wrappers.push_back(wrapper);
        if (wrapper.video_ctx) { set_error("video input is not supported by this bridge"); return false; }
        if (mtmd_bitmap_is_audio(wrapper.bitmap) && !mtmd_support_audio(projector)) {
            set_error("projector does not support audio input"); return false;
        }
        if (!mtmd_bitmap_is_audio(wrapper.bitmap) && !mtmd_support_vision(projector)) {
            set_error("projector does not support image input"); return false;
        }
        bitmaps.push_back(wrapper.bitmap);
    }
    guard.chunks = mtmd_input_chunks_init();
    if (!guard.chunks) { set_error("could not create media chunks"); return false; }
    const mtmd_input_text text = { prompt, std::strlen(prompt), true, true };
    if (mtmd_tokenize(projector, guard.chunks, &text, bitmaps.data(), bitmaps.size()) != 0) {
        set_error("media markers do not match input files or media preprocessing failed"); return false;
    }
    const auto positions = mtmd_helper_get_n_pos(guard.chunks);
    if (positions < 1 || positions + max_tokens > static_cast<llama_pos>(llama_n_ctx(session->context))) {
        set_error("prompt and output exceed the session context"); return false;
    }
    llama_memory_clear(llama_get_memory(session->context), true);
    session->cached_tokens.clear();
    llama_pos new_past = 0;
    if (mtmd_helper_eval_chunks(projector, session->context, guard.chunks, 0, 0,
                                static_cast<int32_t>(llama_n_batch(session->context)), true, &new_past) != 0) {
        set_error("multimodal prompt evaluation failed"); return false;
    }
    session->prompt_tokens = static_cast<int32_t>(new_past);
    session->max_tokens = max_tokens;
    session->generated_tokens = 0;
    session->active = true;
    return true;
}

} // namespace

MLLM_API uint32_t mllm_abi_version(void) {
    return 4;
}

MLLM_API void * mllm_model_open(const char * path, int32_t require_gpu) {
    return mllm_model_open_ex(path, require_gpu, -1);
}

MLLM_API void * mllm_model_open_ex(const char * path, int32_t require_gpu, int32_t gpu_layers) {
    last_error.clear();
    if (path == nullptr || path[0] == '\0' || gpu_layers < -1 || gpu_layers > 10000 || (require_gpu && gpu_layers == 0)) {
        set_error("invalid model path or GPU layer count");
        return nullptr;
    }
    try {
        std::call_once(backend_once, [] {
            ggml_log_set(report_warning_or_error, nullptr);
            llama_log_set(report_warning_or_error, nullptr);
            mtmd_helper_log_set(report_warning_or_error, nullptr);
            ggml_backend_load_all();
            llama_backend_init();
        });
        ggml_backend_dev_t gpu = nullptr;
        for (size_t i = 0; i < ggml_backend_dev_count(); ++i) {
            auto * device = ggml_backend_dev_get(i);
            if (ggml_backend_dev_type(device) == GGML_BACKEND_DEVICE_TYPE_GPU) {
                gpu = device;
                break;
            }
        }
        if (require_gpu && gpu == nullptr) {
            set_error("no GPU backend was found");
            return nullptr;
        }
        const bool use_gpu = gpu != nullptr && gpu_layers != 0;
        auto * result = new Model();
        result->gpu = use_gpu ? gpu : nullptr;
        result->device = use_gpu ? ggml_backend_dev_name(gpu) : "CPU";
        size_t free_before = 0;
        size_t total = 0;
        if (use_gpu) ggml_backend_dev_memory(gpu, &free_before, &total);
        auto params = llama_model_default_params();
        params.n_gpu_layers = use_gpu ? gpu_layers : 0;
        result->selected_devices[0] = result->gpu;
        if (use_gpu) params.devices = result->selected_devices;
        result->raw = llama_model_load_from_file(path, params);
        if (result->raw == nullptr) {
            delete result;
            set_error("llama.cpp could not load the GGUF model");
            return nullptr;
        }
        result->vocab = llama_model_get_vocab(result->raw);
        size_t free_after = 0;
        if (use_gpu) ggml_backend_dev_memory(gpu, &free_after, &total);
        if (free_before > free_after) result->gpu_bytes_estimate = static_cast<int64_t>(free_before - free_after);
        return result;
    } catch (const std::exception & exception) {
        last_error = exception.what();
        return nullptr;
    } catch (...) {
        set_error("unknown native model-loading error");
        return nullptr;
    }
}

MLLM_API int32_t mllm_model_close(void * opaque) {
    auto * model = static_cast<Model *>(opaque);
    if (model == nullptr) return 1;
    std::unique_lock<std::mutex> lock(model->mutex);
    if (model->sessions != 0) {
        set_error("close all model sessions first");
        return 0;
    }
    if (model->projector) mtmd_free(model->projector);
    llama_model_free(model->raw);
    lock.unlock();
    delete model;
    return 1;
}

MLLM_API int32_t mllm_model_device(void * opaque, char * output, int32_t capacity) {
    auto * model = static_cast<Model *>(opaque);
    if (model == nullptr) return -1;
    std::lock_guard<std::mutex> lock(model->mutex);
    return copy_text(model->device, output, capacity);
}

MLLM_API int64_t mllm_model_gpu_bytes_estimate(void * opaque) {
    auto * model = static_cast<Model *>(opaque);
    if (!model) return -1;
    std::lock_guard<std::mutex> lock(model->mutex);
    return model->gpu_bytes_estimate;
}

MLLM_API int32_t mllm_model_chat_template(void * opaque, char * output, int32_t capacity) {
    auto * model = static_cast<Model *>(opaque);
    if (!model) return -1;
    std::lock_guard<std::mutex> lock(model->mutex);
    const char * value = llama_model_chat_template(model->raw, nullptr);
    return copy_text(value ? value : "", output, capacity);
}

MLLM_API int32_t mllm_model_attach_projector(void * opaque, const char * path) {
    last_error.clear();
    auto * model = static_cast<Model *>(opaque);
    if (!model) { set_error("invalid model"); return 0; }
    std::lock_guard<std::mutex> lock(model->mutex);
    if (!model || !path || !path[0] || model->sessions != 0 || model->projector) {
        set_error("attach a projector before creating sessions, once per model");
        return 0;
    }
    auto params = mtmd_context_params_default();
    params.use_gpu = model->gpu != nullptr;
    params.device = model->gpu;
    model->projector = mtmd_init_from_file(path, model->raw, params);
    if (!model->projector) { set_error("could not load a compatible multimodal projector"); return 0; }
    return 1;
}

MLLM_API int32_t mllm_model_supports_vision(void * opaque) {
    auto * model = static_cast<Model *>(opaque);
    if (!model) return 0;
    std::lock_guard<std::mutex> lock(model->mutex);
    return model && model->projector && mtmd_support_vision(model->projector) ? 1 : 0;
}

MLLM_API int32_t mllm_model_supports_audio(void * opaque) {
    auto * model = static_cast<Model *>(opaque);
    if (!model) return 0;
    std::lock_guard<std::mutex> lock(model->mutex);
    return model && model->projector && mtmd_support_audio(model->projector) ? 1 : 0;
}

MLLM_API int32_t mllm_session_media_add(void * opaque, const char * path) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) { set_error("invalid session"); return 0; }
    std::lock_guard<std::mutex> lock(session->model->mutex);
    if (!session || !path || !path[0] || !session->model->projector || session->media_paths.size() >= 32) {
        set_error("invalid media path or missing projector");
        return 0;
    }
    session->media_paths.emplace_back(path);
    return 1;
}

MLLM_API void mllm_session_media_clear(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    if (session) session->media_paths.clear();
}

MLLM_API void * mllm_session_open(void * opaque, int32_t context_tokens) {
    return mllm_session_open_ex(opaque, context_tokens, std::min(context_tokens, 512), 0);
}

MLLM_API void * mllm_session_open_ex(void * opaque, int32_t context_tokens, int32_t batch_tokens, int32_t threads) {
    last_error.clear();
    auto * model = static_cast<Model *>(opaque);
    if (model == nullptr || context_tokens < 64 || context_tokens > 131072 || batch_tokens < 1 || batch_tokens > context_tokens || threads < 0 || threads > 256) {
        set_error("invalid model, context, batch or thread count");
        return nullptr;
    }
    std::lock_guard<std::mutex> lock(model->mutex);
    try {
        if (llama_model_has_encoder(model->raw)) {
            set_error("encoder models are not supported by this text prototype");
            return nullptr;
        }
        auto * session = new Session();
        session->model = model;
        auto params = llama_context_default_params();
        params.n_ctx = static_cast<uint32_t>(context_tokens);
        params.n_batch = static_cast<uint32_t>(batch_tokens);
        if (threads > 0) {
            params.n_threads = threads;
            params.n_threads_batch = threads;
        }
        session->context = llama_init_from_model(model->raw, params);
        if (session->context == nullptr) {
            delete session;
            set_error("could not create the model context");
            return nullptr;
        }
        session->batch = llama_batch_ext_init(session->context);
        auto sampler_params = llama_sampler_chain_default_params();
        session->sampler = llama_sampler_chain_init(sampler_params);
        if (session->batch == nullptr || session->sampler == nullptr) {
            if (session->sampler) llama_sampler_free(session->sampler);
            if (session->batch) llama_batch_ext_free(session->batch);
            llama_free(session->context);
            delete session;
            set_error("could not create the sampler or batch");
            return nullptr;
        }
        llama_sampler_chain_add(session->sampler, llama_sampler_init_greedy());
        ++model->sessions;
        return session;
    } catch (const std::exception & exception) {
        last_error = exception.what();
        return nullptr;
    } catch (...) {
        set_error("unknown native session error");
        return nullptr;
    }
}

MLLM_API int32_t mllm_session_generate(void * opaque, const char * prompt, int32_t max_tokens) {
    return mllm_session_generate_ex(opaque, prompt, max_tokens, 0.0, 40, 0.95, 0, 1.0);
}

MLLM_API int32_t mllm_session_generate_ex(void * opaque, const char * prompt, int32_t max_tokens,
                                         double temperature, int32_t top_k, double top_p,
                                         uint32_t seed, double repeat_penalty) {
    if (mllm_session_begin(opaque, prompt, max_tokens, temperature, top_k, top_p, seed, repeat_penalty) != 0) return -1;
    while (true) {
        const auto status = mllm_session_next(opaque);
        if (status < 0) return -1;
        if (status == 0) break;
    }
    auto * session = static_cast<Session *>(opaque);
    return session->result.size() <= static_cast<size_t>(INT32_MAX) ? static_cast<int32_t>(session->result.size()) : -1;
}

MLLM_API int32_t mllm_session_begin(void * opaque, const char * prompt, int32_t max_tokens,
                                    double temperature, int32_t top_k, double top_p,
                                    uint32_t seed, double repeat_penalty) {
    last_error.clear();
    auto * session = static_cast<Session *>(opaque);
    if (session == nullptr || prompt == nullptr || max_tokens < 1 || max_tokens > 8192 ||
        !std::isfinite(temperature) || temperature < 0 || temperature > 5 || top_k < 0 || top_k > 100000 ||
        !std::isfinite(top_p) || top_p <= 0 || top_p > 1 ||
        !std::isfinite(repeat_penalty) || repeat_penalty <= 0 || repeat_penalty > 5) {
        set_error("invalid generation or sampling settings");
        return -1;
    }
    std::lock_guard<std::mutex> lock(session->model->mutex);
    try {
        session->active = false;
        session->result.clear();
        session->piece.clear();
        session->pending_piece.clear();
        session->reused_tokens = 0;
        session->prompt_tokens = 0;
        session->generated_tokens = 0;
        session->first_token_ms = -1;
        session->finish_reason = 0;
        session->started_at = std::chrono::steady_clock::now();
        session->finished_at = session->started_at;
        if (!session->media_paths.empty()) {
            llama_sampler_free(session->sampler);
            session->sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
            if (!session->sampler) { set_error("could not create the sampler"); return -1; }
            if (repeat_penalty != 1.0) {
                llama_sampler_chain_add(session->sampler, llama_sampler_init_penalties(
                    llama_vocab_n_tokens(session->model->vocab), 64, static_cast<float>(repeat_penalty), 0, 0));
            }
            if (temperature == 0.0) {
                llama_sampler_chain_add(session->sampler, llama_sampler_init_greedy());
            } else {
                if (top_k > 0) llama_sampler_chain_add(session->sampler, llama_sampler_init_top_k(top_k));
                if (top_p < 1.0) llama_sampler_chain_add(session->sampler, llama_sampler_init_top_p(static_cast<float>(top_p), 1));
                llama_sampler_chain_add(session->sampler, llama_sampler_init_temp(static_cast<float>(temperature)));
                llama_sampler_chain_add(session->sampler, llama_sampler_init_dist(seed));
            }
            return eval_media_prompt(session, prompt, max_tokens) ? 0 : -1;
        }
        const auto prompt_length = std::strlen(prompt);
        if (prompt_length > INT32_MAX) {
            set_error("prompt is too long");
            return -1;
        }
        const auto wanted = llama_tokenize(session->model->vocab, prompt, static_cast<int32_t>(prompt_length), nullptr, 0, true, true);
        if (wanted >= 0 || wanted == INT32_MIN) {
            set_error("could not measure prompt tokens");
            return -1;
        }
        const auto token_count = -wanted;
        if (token_count < 1 || token_count + max_tokens > static_cast<int32_t>(llama_n_ctx(session->context))) {
            set_error("prompt and output exceed the session context");
            return -1;
        }
        std::vector<llama_token> tokens(static_cast<size_t>(token_count));
        if (llama_tokenize(session->model->vocab, prompt, static_cast<int32_t>(prompt_length), tokens.data(), token_count, true, true) != token_count) {
            set_error("prompt tokenization failed");
            return -1;
        }
        llama_sampler_free(session->sampler);
        session->sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
        if (session->sampler == nullptr) {
            set_error("could not create the sampler");
            return -1;
        }
        if (repeat_penalty != 1.0) {
            llama_sampler_chain_add(session->sampler, llama_sampler_init_penalties(
                llama_vocab_n_tokens(session->model->vocab), 64, static_cast<float>(repeat_penalty), 0, 0));
        }
        if (temperature == 0.0) {
            llama_sampler_chain_add(session->sampler, llama_sampler_init_greedy());
        } else {
            if (top_k > 0) llama_sampler_chain_add(session->sampler, llama_sampler_init_top_k(top_k));
            if (top_p < 1.0) llama_sampler_chain_add(session->sampler, llama_sampler_init_top_p(static_cast<float>(top_p), 1));
            llama_sampler_chain_add(session->sampler, llama_sampler_init_temp(static_cast<float>(temperature)));
            llama_sampler_chain_add(session->sampler, llama_sampler_init_dist(seed));
        }
        size_t common = 0;
        while (common < tokens.size() && common < session->cached_tokens.size() && tokens[common] == session->cached_tokens[common]) ++common;
        if (common == session->cached_tokens.size() && common > 0) {
            session->reused_tokens = static_cast<int32_t>(common);
        } else {
            const size_t keep = common > 0 ? common - 1 : 0;
            if (keep == 0 || !llama_memory_seq_rm(llama_get_memory(session->context), 0, static_cast<llama_pos>(keep), -1)) {
                llama_memory_clear(llama_get_memory(session->context), true);
                session->cached_tokens.clear();
            } else {
                session->cached_tokens.resize(keep);
                session->reused_tokens = static_cast<int32_t>(keep);
            }
        }
        const auto batch_limit = static_cast<int32_t>(llama_n_batch(session->context));
        for (int32_t offset = session->reused_tokens; offset < token_count; offset += batch_limit) {
            const auto count = std::min(batch_limit, token_count - offset);
            if (!add_tokens(session, tokens.data() + offset, count, offset, offset + count == token_count)) return -1;
        }
        session->cached_tokens.insert(session->cached_tokens.end(), tokens.begin() + session->reused_tokens, tokens.end());
        session->prompt_tokens = token_count;
        session->max_tokens = max_tokens;
        session->generated_tokens = 0;
        session->active = true;
        return 0;
    } catch (const std::exception & exception) {
        last_error = exception.what();
        return -1;
    } catch (...) {
        set_error("unknown native generation start error");
        return -1;
    }
}

MLLM_API int32_t mllm_session_set_timeout(void * opaque, int32_t timeout_ms) {
    auto * session = static_cast<Session *>(opaque);
    if (!session || timeout_ms < 0 || timeout_ms > 3600000) {
        set_error("timeout must be 0..3600000 milliseconds");
        return 0;
    }
    std::lock_guard<std::mutex> lock(session->model->mutex);
    if (session->active) { set_error("cannot change timeout during generation"); return 0; }
    session->timeout_ms = timeout_ms;
    return 1;
}

MLLM_API void mllm_session_clear_stops(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    if (!session->active) session->stop_sequences.clear();
}

MLLM_API int32_t mllm_session_add_stop(void * opaque, const char * text) {
    auto * session = static_cast<Session *>(opaque);
    if (!session || !text || !text[0]) { set_error("stop sequence must be non-empty"); return 0; }
    std::lock_guard<std::mutex> lock(session->model->mutex);
    if (session->active || session->stop_sequences.size() >= 16 || std::strlen(text) > 128 ||
        !utf8_complete(text)) {
        set_error("invalid stop sequence or active generation");
        return 0;
    }
    session->stop_sequences.emplace_back(text);
    return 1;
}

MLLM_API int32_t mllm_session_next(void * opaque) {
    last_error.clear();
    auto * session = static_cast<Session *>(opaque);
    if (session == nullptr) { set_error("invalid session"); return -1; }
    std::lock_guard<std::mutex> lock(session->model->mutex);
    session->piece.clear();
    if (!session->active) return 0;
    try {
        while (session->active) {
            if (session->timeout_ms > 0 && elapsed_ms(session) >= session->timeout_ms) {
                set_error("generation timed out");
                finish(session, 5);
                return -1;
            }
            const auto token = llama_sampler_sample(session->sampler, session->context, -1);
            if (llama_vocab_is_eog(session->model->vocab, token)) {
                return emit_pending(session, 1);
            }
            char piece[1024];
            const auto size = llama_token_to_piece(session->model->vocab, token, piece, sizeof(piece), 0, true);
            if (size < 0 || size > static_cast<int32_t>(sizeof(piece))) {
                set_error("generated token does not fit the output buffer");
                finish(session, 6);
                return -1;
            }
            session->pending_piece.append(piece, static_cast<size_t>(size));
            ++session->generated_tokens;
            if (session->first_token_ms < 0) session->first_token_ms = elapsed_ms(session);
            if (!add_tokens(session, &token, 1, session->prompt_tokens + session->generated_tokens - 1, true)) {
                finish(session, 6);
                return -1;
            }
            session->cached_tokens.push_back(token);
            if (session->timeout_ms > 0 && elapsed_ms(session) >= session->timeout_ms) {
                set_error("generation timed out");
                finish(session, 5);
                return -1;
            }
            const auto status = emit_pending(session, session->generated_tokens >= session->max_tokens ? 2 : 0);
            if (status != 2) return status;
        }
        return 0;
    } catch (const std::exception & exception) {
        last_error = exception.what();
        finish(session, 6);
        return -1;
    } catch (...) {
        set_error("unknown native generation step error");
        finish(session, 6);
        return -1;
    }
}

MLLM_API int32_t mllm_session_piece(void * opaque, char * output, int32_t capacity) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return -1;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    return copy_text(session->piece, output, capacity);
}

MLLM_API void mllm_session_cancel(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    if (session->active) finish(session, 4);
}

MLLM_API int32_t mllm_session_reused_tokens(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return -1;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    return session->reused_tokens;
}

MLLM_API int32_t mllm_session_prompt_tokens(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return -1;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    return session->prompt_tokens;
}

MLLM_API int32_t mllm_session_output_tokens(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return -1;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    return session->generated_tokens;
}

MLLM_API int64_t mllm_session_elapsed_ms(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return -1;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    return elapsed_ms(session);
}

MLLM_API int64_t mllm_session_first_token_ms(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return -1;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    return session->first_token_ms;
}

MLLM_API int32_t mllm_session_finish_reason(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return -1;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    return session->finish_reason;
}

MLLM_API int32_t mllm_session_result(void * opaque, char * output, int32_t capacity) {
    auto * session = static_cast<Session *>(opaque);
    if (!session) return -1;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    return copy_text(session->result, output, capacity);
}

MLLM_API void mllm_session_close(void * opaque) {
    auto * session = static_cast<Session *>(opaque);
    if (session == nullptr) return;
    std::lock_guard<std::mutex> lock(session->model->mutex);
    llama_sampler_free(session->sampler);
    llama_batch_ext_free(session->batch);
    llama_free(session->context);
    --session->model->sessions;
    delete session;
}

MLLM_API int32_t mllm_last_error(char * output, int32_t capacity) {
    return copy_text(last_error, output, capacity);
}
