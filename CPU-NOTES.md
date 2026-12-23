# CPU verification log

The MiniCrypTool2 consumer pins v1.0.0. Work in a linked worktree to protect local GUI edits. Its unmodified Qwen3.5-2B CPU workspace attempt exceeded 180 seconds without an answer. Added a narrow projection benchmark. Not compiled yet. Next compile tests/llm_cpu_profile.ml for windows-x64 with MiniLang 1.3.37 and run it with Qwen_Qwen3.5-2B-Q4_K_M.gguf.

On d3bc615 the 2048-wide Q4_K projection took 110 ms for 256 rows at batch 16 sequentially and 32 ms with a pool of eight, with coarse timer resolution. Added a Win64 MASM SIMD math library, MiniLang projection wrappers and comparisons to the scalar implementation. ml64 and link passed after correcting the segment alignment. New MiniLang tests uncompiled. Next build-cpu-kernels.ps1 -Output build/cpu and compile and run tests/llm_packed_cpu.ml with the same model. No decoder integration yet.

On 0e0c62d all five formats in Qwen3.5-2B (F32, Q4_K, Q5_K, Q6_K, Q8_0) passed scalar/AVX2 row comparisons and projection tolerance checks. Integrated packed Qwen text prefill, decode, recurrent state checkpoints and greedy sampling behind MLLM_CPU_AVX2. Untested. Next build-cpu-kernels.ps1 and tests/llm_qwen_cpu_chat.ml with -DMLLM_CPU_AVX2=1 and the Qwen 2B file.

7646c52 failed to compile because the test referenced loop-local stats after its scope. Declared stats before the loop. Next retry tests/llm_qwen_cpu_chat.ml with the same flags.

3feae68 ran on CPU AVX2. Qwen3.5-2B opened in 1156 ms and returned Hello, Bye and Hello in 578, 578 and 516 ms, with 0, 30 and 52 reused input tokens. MiniCrypTool2 integration test compiling. Enabled automatic discovery of ml64/link with -PortableCpu opt-out and included the optional DLL alongside Windows binaries. Added scalar comparisons of full synthetic prefill, token decoding and rewind. Not compiled. Next run tests/llm_packed_cpu.ml and scripts/windows/build.ps1 -Backend CPU -CompilerRoot ../MiniLangCompilerOptimization/MiniLangCompilerML. No installer build requested.

On 884e8de the scalar comparison, reset and rewind passed. The Windows CPU CLI and GUI compiled with MiniLangCompilerML 1.3.37 and the CLI reported cpu-avx2 with Hello and Bye. Merge with c33cdf3 preserves its plugin build and installer entries. Plugin integration untested. Next scripts/windows/build.ps1 -Backend CPU -CompilerRoot ../MiniLangCompilerOptimization/MiniLangCompilerML and run build/windows-x64-cpu/MiniLLCli.exe --cpu --model <file> --reasoning off --max-tokens 12. No package build.

On f81cbdd, the Windows model plugins and CLI built and Qwen3.5-2B answered Hello and Bye on cpu-avx2, reusing 30 prompt tokens. GUI build in progress. The portable batch smoke passed on Windows and WSL on the pinned version. Merged the concurrent 37a3de model loaders. Combined version untested. Next rebuild the Windows model plugins, then compile apps/MiniLLCli.ml and apps/MiniLLMGui.ml with MLLM_CPU_AVX2=1 and repeat the two-turn CPU probe.

## Integration checks on Windows x64

The concurrent model loader merge d69ed6d passed the CPU CLI and GUI builds
with MiniLangCompilerPy 1.3.37 and the model DLLs compiled with
MiniLangCompilerML 1.3.37. The first manual plugin build used a relative
output directory and failed to create the output file. Using the absolute
path from build.ps1 worked. Use only build/imports for the tests after a
plugin build. Adding the original standard library as a second include
directory produced an ambiguous import.

The numeric tests passed for F32, Q4_K, Q5_K, Q6_K and Q8_0 and for mixed
recurrent and attention layers across batched input, rewind, reset and
single-token evaluation. Qwen3.5-2B-Q4_K_M opened in 1281 ms on a Ryzen 9
9900X and returned Hello, Bye and Hello in 625, 563 and 500 ms with 0, 30
and 52 reused tokens. A separate CLI run with one worker, batch 7,
temperature 0.1, repeat penalty 1.05 and /reset passed with no reuse after
reset. Timings are local observations with a warm file cache.

To repeat after running the Windows CPU build, set $gguf to the local model
file and $compilerPy to the MiniLangCompilerPy 1.3.37 repository directory.

```powershell
$out = 'build/windows-x64-cpu'
foreach ($name in 'llm_packed_cpu','llm_qwen_cpu_chat') {
    & python "$compilerPy/mlc_win64.py" "tests/$name.ml" "$out/$name.exe" -I build/imports --target windows-x64 --gc-concurrent --gc-limit 256m --heap-reserve 80g -DMLLM_CPU_AVX2=1
    if ($LASTEXITCODE) { throw "Compile failed for $name" }
    & "./$out/$name.exe" $gguf
    if ($LASTEXITCODE) { throw "Check failed for $name" }
}
```

The Windows CPU build via scripts/windows/build.ps1 completed with both
the CLI and GUI on f81cbdd. On d69ed6d the GUI was compiled, the CLI and
numeric tests were executed. No installer, package, GPU benchmark or
Linux SIMD backend was tested. The pinned Windows consumer also ran
the real MiniCrypTool2 agent with Qwen3.5-2B from an empty document,
saved three components with two connections, and observed the output
KDOOR for HALLO. The less specific first attempt hit the tool round limit.
The exact guided prompt and commands are in MiniCrypTool2 CrypLLM/README.md.
Next run scripts/windows/build.ps1 -Backend CPU for a fresh local build.

Profiled the pinned MiniCrypTool2 agent with Qwen3.5-2B. First token took 30937 ms for 1583 tokens, then 21828 ms for 889 new tokens. Parallelize independent attention rows over contiguous KV heads, reuse per-worker scratch and compute rotary values once per token across layers. Added causal prefill and rewind comparisons for grouped and multiple KV heads. Changes uncompiled. Next compile and run tests/llm_packed_cpu.ml with the local Qwen GGUF, then repeat the workspace test.

On 4c86eb0 the scalar comparison, long batch, rewind, reset and the five Qwen3.5-2B weight formats passed. The agent baseline confirms a full new 3215-token prefill after the first connection. MiniCrypTool2 now keeps ordinary verification instructions stable. Merged the same CPU backend into the plugin version. Integration untested. Next rebuild the Windows model plugins and run tests/llm_packed_cpu.ml and tests/llm_qwen_cpu_chat.ml as above.

On 181ee43, Windows model plugins rebuilt successfully. Both attention layouts passed the single-thread reference and rewind comparisons. The Qwen3.5-2B CPU test returned Hello, Bye and Hello with 0, 30 and 52 reused tokens. The pinned consumer and plugin revisions use identical packed decoder and assembly sources. Only the Windows packed decoder changed. No package or GPU tests. Next run the CPU section of MiniCrypTool2 CrypLLM/README.md to reproduce the integrated tool profile.
