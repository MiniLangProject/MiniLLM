# CPU verification log

The MiniCrypTool2 consumer pins v1.0.0. Work in a linked worktree to protect local GUI edits. Its unmodified Qwen3.5-2B CPU workspace attempt exceeded 180 seconds without an answer. Added a narrow projection benchmark. Not compiled yet. Next compile tests/llm_cpu_profile.ml for windows-x64 with MiniLang 1.3.37 and run it with Qwen_Qwen3.5-2B-Q4_K_M.gguf.

On d3bc615 the 2048-wide Q4_K projection took 110 ms for 256 rows at batch 16 sequentially and 32 ms with a pool of eight, with coarse timer resolution. Added a Win64 MASM SIMD math library, MiniLang projection wrappers and comparisons to the scalar implementation. ml64 and link passed after correcting the segment alignment. New MiniLang tests uncompiled. Next build-cpu-kernels.ps1 -Output build/cpu and compile and run tests/llm_packed_cpu.ml with the same model. No decoder integration yet.

On 0e0c62d all five formats in Qwen3.5-2B (F32, Q4_K, Q5_K, Q6_K, Q8_0) passed scalar/AVX2 row comparisons and projection tolerance checks. Integrated packed Qwen text prefill, decode, recurrent state checkpoints and greedy sampling behind MLLM_CPU_AVX2. Untested. Next build-cpu-kernels.ps1 and tests/llm_qwen_cpu_chat.ml with -DMLLM_CPU_AVX2=1 and the Qwen 2B file.

7646c52 failed to compile because the test referenced loop-local stats after its scope. Declared stats before the loop. Next retry tests/llm_qwen_cpu_chat.ml with the same flags.

3feae68 ran on CPU AVX2. Qwen3.5-2B opened in 1156 ms and returned Hello, Bye and Hello in 578, 578 and 516 ms, with 0, 30 and 52 reused input tokens. MiniCrypTool2 integration test compiling. Enabled automatic discovery of ml64/link with -PortableCpu opt-out and included the optional DLL alongside Windows binaries. Added scalar comparisons of full synthetic prefill, token decoding and rewind. Not compiled. Next run tests/llm_packed_cpu.ml and scripts/windows/build.ps1 -Backend CPU -CompilerRoot ../MiniLangCompilerOptimization/MiniLangCompilerML. No installer build requested.

On 884e8de the scalar comparison, reset and rewind passed. The Windows CPU CLI and GUI compiled with MiniLangCompilerML 1.3.37 and the CLI reported cpu-avx2 with Hello and Bye. Merge with c33cdf3 preserves its plugin build and installer entries. Plugin integration untested. Next scripts/windows/build.ps1 -Backend CPU -CompilerRoot ../MiniLangCompilerOptimization/MiniLangCompilerML and run build/windows-x64-cpu/MiniLLCli.exe --cpu --model <file> --reasoning off --max-tokens 12. No package build.

On f81cbdd, the Windows model plugins and CLI built and Qwen3.5-2B answered Hello and Bye on cpu-avx2, reusing 30 prompt tokens. GUI build in progress. The portable batch smoke passed on Windows and WSL on the pinned version. Merged the concurrent 37a3de model loaders. Combined version untested. Next rebuild the Windows model plugins, then compile apps/MiniLLCli.ml and apps/MiniLLMGui.ml with MLLM_CPU_AVX2=1 and repeat the two-turn CPU probe.
