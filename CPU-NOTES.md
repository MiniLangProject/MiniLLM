# CPU verification log

The MiniCrypTool2 consumer pins v1.0.0. Work in a linked worktree to protect local GUI edits. Its unmodified Qwen3.5-2B CPU workspace attempt exceeded 180 seconds without an answer. Added a narrow projection benchmark. Not compiled yet. Next compile tests/llm_cpu_profile.ml for windows-x64 with MiniLang 1.3.37 and run it with Qwen_Qwen3.5-2B-Q4_K_M.gguf.

On d3bc615 the 2048-wide Q4_K projection took 110 ms for 256 rows at batch 16 sequentially and 32 ms with a pool of eight, with coarse timer resolution. Added a Win64 MASM SIMD math library, MiniLang projection wrappers and comparisons to the scalar implementation. ml64 and link passed after correcting the segment alignment. New MiniLang tests uncompiled. Next build-cpu-kernels.ps1 -Output build/cpu and compile and run tests/llm_packed_cpu.ml with the same model. No decoder integration yet.
