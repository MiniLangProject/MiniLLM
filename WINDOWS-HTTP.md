# Windows remote chat

MiniCrypTool2 44b97883 with MiniLLM 4c86eb0 and MiniLang 1.3.37 failed to prepare 97 of 1,000 requests during concurrent Windows string calls. The first failure was WinHttpAddRequestHeaders. All 32 serial attempts passed. No request was sent. The compiler shares wstr storage by argument position across threads.

Use per-call UTF-16 buffers for remote WinHTTP strings and the existing UTF-8 bytes for DPAPI and POST data. Added tests/llm_remote_text.ml. Reviewed, not compiled yet. Next run the offline test with mlc_win64.py tests/llm_remote_text.ml build/remote-text.exe --target windows-x64 -I <compiler> -I . and then build/remote-text.exe. Recheck CrypLLM/Tests/RequestPreparation.ml2 in MiniCrypTool2 with this revision.

On the v1.1.0 integration branch the Windows model plugin DLLs compiled with MiniLang Python 1.3.37. The remote regression executable requires the generated plugin asset imports. Allow downstream projects to generate those modules in their build directory without copying either repository's standard library. The new importer arguments are untested. Next call Prepare-MiniLLMImports with -ImportRoot <output> -GeneratedOnly and retry the remote test with that import path and the model plugin ABI.

The generated imports and standalone remote regression passed on 351ad05. MiniCrypTool2 uses the default GC for its native components. Its host rejected mixed GC libraries (MiniLang error 1981). Allow its MiniLLM plugins and ABI to use the same default GC. The standalone MiniLLM apps still build with concurrent GC. This option is untested. Rebuild the ABI and plugins with -UseDefaultGc and run the MiniCrypTool2 local and remote chat tests.
