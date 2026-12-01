#pragma once

#include <stdint.h>

#ifdef _WIN32
#define MLLM_API extern "C" __declspec(dllexport)
#else
#define MLLM_API extern "C" __attribute__((visibility("default")))
#endif

// Version 4 adds generation limits, stop sequences and usage telemetry.
MLLM_API uint32_t mllm_abi_version(void);
MLLM_API void * mllm_model_open(const char * path, int32_t require_gpu);
MLLM_API void * mllm_model_open_ex(const char * path, int32_t require_gpu, int32_t gpu_layers);
MLLM_API int32_t mllm_model_close(void * model);
MLLM_API int32_t mllm_model_device(void * model, char * output, int32_t capacity);
MLLM_API int64_t mllm_model_gpu_bytes_estimate(void * model);
MLLM_API int32_t mllm_model_chat_template(void * model, char * output, int32_t capacity);
MLLM_API int32_t mllm_model_attach_projector(void * model, const char * path);
MLLM_API int32_t mllm_model_supports_vision(void * model);
MLLM_API int32_t mllm_model_supports_audio(void * model);
MLLM_API void * mllm_session_open(void * model, int32_t context_tokens);
MLLM_API void * mllm_session_open_ex(void * model, int32_t context_tokens, int32_t batch_tokens, int32_t threads);
MLLM_API int32_t mllm_session_generate(void * session, const char * prompt, int32_t max_tokens);
MLLM_API int32_t mllm_session_generate_ex(void * session, const char * prompt, int32_t max_tokens,
                                         double temperature, int32_t top_k, double top_p,
                                         uint32_t seed, double repeat_penalty);
MLLM_API int32_t mllm_session_begin(void * session, const char * prompt, int32_t max_tokens,
                                    double temperature, int32_t top_k, double top_p,
                                    uint32_t seed, double repeat_penalty);
MLLM_API int32_t mllm_session_set_timeout(void * session, int32_t timeout_ms);
MLLM_API void mllm_session_clear_stops(void * session);
MLLM_API int32_t mllm_session_add_stop(void * session, const char * text);
// 1 = token piece ready, 0 = finished/cancelled, -1 = error.
MLLM_API int32_t mllm_session_next(void * session);
MLLM_API int32_t mllm_session_piece(void * session, char * output, int32_t capacity);
MLLM_API void mllm_session_cancel(void * session);
MLLM_API int32_t mllm_session_reused_tokens(void * session);
MLLM_API int32_t mllm_session_prompt_tokens(void * session);
MLLM_API int32_t mllm_session_output_tokens(void * session);
MLLM_API int64_t mllm_session_elapsed_ms(void * session);
MLLM_API int64_t mllm_session_first_token_ms(void * session);
// 0=none, 1=eog, 2=max_tokens, 3=stop, 4=cancel, 5=timeout, 6=error.
MLLM_API int32_t mllm_session_finish_reason(void * session);
MLLM_API int32_t mllm_session_media_add(void * session, const char * path);
MLLM_API void mllm_session_media_clear(void * session);
MLLM_API int32_t mllm_session_result(void * session, char * output, int32_t capacity);
MLLM_API void mllm_session_close(void * session);
MLLM_API int32_t mllm_last_error(char * output, int32_t capacity);
