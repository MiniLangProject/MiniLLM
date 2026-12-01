// Optional native bridge test: two sessions sharing one model, on two threads.
#include "minilang_llm.h"

#include <atomic>
#include <iostream>
#include <thread>

int main(int argc, char ** argv) {
    if (argc != 2) return 2;
    void * model = mllm_model_open_ex(argv[1], 0, 0);
    if (!model) return 3;
    void * first = mllm_session_open_ex(model, 512, 128, 2);
    void * second = mllm_session_open_ex(model, 512, 128, 2);
    if (!first || !second) return 4;
    std::atomic<int> failures{0};
    auto generate = [&failures](void * session, const char * prompt) {
        if (mllm_session_generate(session, prompt, 12) < 0 ||
            mllm_session_output_tokens(session) <= 0 ||
            mllm_session_finish_reason(session) == 6) ++failures;
    };
    std::thread a(generate, first, "<|start_header_id|>user<|end_header_id|>\n\nSay hello.<|eot_id|><|start_header_id|>assistant<|end_header_id|>\n\n");
    std::thread b(generate, second, "<|start_header_id|>user<|end_header_id|>\n\nSay goodbye.<|eot_id|><|start_header_id|>assistant<|end_header_id|>\n\n");
    a.join();
    b.join();
    mllm_session_close(first);
    mllm_session_close(second);
    if (!mllm_model_close(model) || failures != 0) return 5;
    std::cout << "LLM CONCURRENCY [OK]\n";
}
