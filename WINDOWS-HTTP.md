# Windows remote chat

MiniCrypTool2 44b97883 with MiniLLM 4c86eb0 and MiniLang 1.3.37 failed to prepare 97 of 1,000 requests during concurrent Windows string calls. The first failure was WinHttpAddRequestHeaders. All 32 serial attempts passed. No request was sent. The compiler shares wstr storage by argument position across threads.

Use per-call UTF-16 buffers for remote WinHTTP strings and the existing UTF-8 bytes for DPAPI and POST data. Added tests/llm_remote_text.ml. Reviewed, not compiled yet. Next run the offline test with mlc_win64.py tests/llm_remote_text.ml build/remote-text.exe --target windows-x64 -I <compiler> -I . and then build/remote-text.exe. Recheck CrypLLM/Tests/RequestPreparation.ml2 in MiniCrypTool2 with this revision.
