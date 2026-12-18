# Local builds

Build the Windows executables directly with `scripts/windows/build.ps1`. The desktop app is `build/windows-x64/MiniLLMGui.exe` and the CLI is `build/windows-x64/MiniLLCli.exe`. Keep the CLI compatible with Linux and test changes there when applicable.

Skip packaging scripts, release archives and unpacked package checks unless the user explicitly requests a package.
