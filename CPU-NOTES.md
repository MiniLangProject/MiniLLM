# CPU verification log

The MiniCrypTool2 consumer pins v1.0.0. Work in a linked worktree to protect local GUI edits. Its unmodified Qwen3.5-2B CPU workspace attempt exceeded 180 seconds without an answer. Added a narrow projection benchmark. Not compiled yet. Next compile tests/llm_cpu_profile.ml for windows-x64 with MiniLang 1.3.37 and run it with Qwen_Qwen3.5-2B-Q4_K_M.gguf.

On d3bc615 the 2048-wide Q4_K projection took 110 ms for 256 rows at batch 16 sequentially and 32 ms with a pool of eight, with coarse timer resolution. Added a Win64 MASM SIMD math library, MiniLang projection wrappers and comparisons to the scalar implementation. ml64 and link passed after correcting the segment alignment. New MiniLang tests uncompiled. Next build-cpu-kernels.ps1 -Output build/cpu and compile and run tests/llm_packed_cpu.ml with the same model. No decoder integration yet.

On 0e0c62d all five formats in Qwen3.5-2B (F32, Q4_K, Q5_K, Q6_K, Q8_0) passed scalar/AVX2 row comparisons and projection tolerance checks. Integrated packed Qwen text prefill, decode, recurrent state checkpoints and greedy sampling behind MLLM_CPU_AVX2. Untested. Next build-cpu-kernels.ps1 and tests/llm_qwen_cpu_chat.ml with -DMLLM_CPU_AVX2=1 and the Qwen 2B file.

7646c52 failed to compile because the test referenced loop-local stats after its scope. Declared stats before the loop. Next retry tests/llm_qwen_cpu_chat.ml with the same flags.

3feae68 ran on CPU AVX2. Qwen3.5-2B opened in 1156 ms and returned Hello, Bye and Hello in 578, 578 and 516 ms, with 0, 30 and 52 reused input tokens. MiniCrypTool2 integration test compiling. Enabled automatic discovery of ml64/link with -PortableCpu opt-out and included the optional DLL alongside Windows binaries. Added scalar comparisons of full synthetic prefill, token decoding and rewind. Not compiled. Next run tests/llm_packed_cpu.ml and scripts/windows/build.ps1 -Backend CPU -CompilerRoot ../MiniLangCompilerOptimization/MiniLangCompilerML. No installer build requested.

Profiled the pinned MiniCrypTool2 agent with Qwen3.5-2B. First token took 30937 ms for 1583 tokens, then 21828 ms for 889 new tokens. Parallelize independent attention rows over contiguous KV heads, reuse per-worker scratch and compute rotary values once per token across layers. Added causal prefill and rewind comparisons for grouped and multiple KV heads. Changes uncompiled. Next compile and run tests/llm_packed_cpu.ml with the local Qwen GGUF, then repeat the workspace test.
