# Verify native MiniGui settings events and language persistence across restarts.
[CmdletBinding()]
param(
  [Parameter(Mandatory)] [string]$Gui,
  [Parameter(Mandatory)] [string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class MiniLLMGuiEvents {
    private delegate bool EnumCallback(IntPtr window, IntPtr parameter);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumCallback callback, IntPtr parameter);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr window, EnumCallback callback, IntPtr parameter);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
    [DllImport("user32.dll")] private static extern int GetWindowLongW(IntPtr window, int index);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr window, StringBuilder text, int limit);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr window, StringBuilder text, int limit);
    [DllImport("user32.dll")] private static extern IntPtr SendMessageTimeoutW(IntPtr window, uint message, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "SendMessageTimeoutW")]
    private static extern IntPtr FindComboItem(IntPtr window, uint message, IntPtr wParam, string lParam, uint flags, uint timeout, out IntPtr result);

    public static IntPtr FindWindow(uint pid) {
        IntPtr found = IntPtr.Zero;
        EnumWindows((window, parameter) => {
            uint owner;
            GetWindowThreadProcessId(window, out owner);
            if (owner != pid || !Text(window).StartsWith("MiniLLM")) return true;
            found = window;
            return false;
        }, IntPtr.Zero);
        return found;
    }

    private static IntPtr FindChild(IntPtr parent, Func<IntPtr, string, bool> matches) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(parent, (window, parameter) => {
            var className = new StringBuilder(32);
            GetClassName(window, className, className.Capacity);
            if (!matches(window, className.ToString())) return true;
            found = window;
            return false;
        }, IntPtr.Zero);
        return found;
    }

    public static IntPtr FindControl(IntPtr parent, string caption, string kind) {
        return FindChild(parent, (window, className) =>
            String.Equals(className, kind, StringComparison.OrdinalIgnoreCase) && Text(window) == caption);
    }

    public static IntPtr FindCombo(IntPtr parent, string item) {
        return FindChild(parent, (window, className) =>
            String.Equals(className, "ComboBox", StringComparison.OrdinalIgnoreCase) && ComboIndex(window, item) >= 0);
    }

    public static long ComboIndex(IntPtr combo, string item) {
        IntPtr index;
        if (FindComboItem(combo, 0x158, new IntPtr(-1), item, 2, 3000, out index) == IntPtr.Zero)
            throw new InvalidOperationException("MiniLLMGui did not handle native combo item search.");
        return index.ToInt64();
    }

    public static bool Shown(IntPtr window) {
        return (GetWindowLongW(window, -16) & 0x10000000) != 0;
    }

    public static long Send(IntPtr window, uint message, int value) {
        IntPtr result;
        if (SendMessageTimeoutW(window, message, new IntPtr(value), IntPtr.Zero, 2, 3000, out result) == IntPtr.Zero)
            throw new InvalidOperationException("MiniLLMGui did not handle native message " + message);
        return result.ToInt64();
    }

    private static string Text(IntPtr window) {
        var buffer = new StringBuilder(128);
        GetWindowText(window, buffer, buffer.Capacity);
        return buffer.ToString();
    }
}
'@

$guiPath = (Resolve-Path -LiteralPath $Gui).Path
$outputRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
$appData = Join-Path $outputRoot ("events-appdata-" + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($appData) | Out-Null
$workspacePath = Join-Path $appData 'MiniLLM/workspace.json'
$previousAppData = $env:APPDATA
$guiState = @{ Process = $null; Window = [IntPtr]::Zero }

function Start-Settings([string]$SettingsCaption, [string]$GeneralCaption, [string]$ModuleInstallCaption) {
  $guiState.Process = Start-Process -FilePath $guiPath -PassThru -WindowStyle Hidden
  $deadline = [Diagnostics.Stopwatch]::StartNew()
  while ($deadline.Elapsed.TotalSeconds -lt 12) {
    if ($guiState.Process.HasExited) { throw "MiniLLMGui exited during startup with code $($guiState.Process.ExitCode)." }
    $guiState.Window = [MiniLLMGuiEvents]::FindWindow($guiState.Process.Id)
    if ($guiState.Window -ne [IntPtr]::Zero) {
      $drawer = [MiniLLMGuiEvents]::FindControl($guiState.Window, $SettingsCaption, 'Button')
      $general = [MiniLLMGuiEvents]::FindControl($guiState.Window, $GeneralCaption, 'Button')
      $module = [MiniLLMGuiEvents]::FindControl($guiState.Window, $ModuleInstallCaption, 'Button')
      if ($drawer -ne [IntPtr]::Zero -and $general -ne [IntPtr]::Zero -and $module -ne [IntPtr]::Zero -and ![MiniLLMGuiEvents]::Shown($module)) {
        [void][MiniLLMGuiEvents]::Send($drawer, 0xF5, 0) # BM_CLICK
        return
      }
    }
    Start-Sleep -Milliseconds 50
  }
  throw "MiniLLMGui did not start with '$SettingsCaption' and '$GeneralCaption'."
}

function Assert-GeneralSettings([string]$GeneralCaption, [string]$LanguageCaption, [string]$ExpectedSelection) {
  $general = [MiniLLMGuiEvents]::FindControl($guiState.Window, $GeneralCaption, 'Button')
  $label = [MiniLLMGuiEvents]::FindControl($guiState.Window, $LanguageCaption, 'Static')
  $combo = [MiniLLMGuiEvents]::FindCombo($guiState.Window, 'Deutsch')
  if ($general -eq [IntPtr]::Zero -or $label -eq [IntPtr]::Zero -or $combo -eq [IntPtr]::Zero -or
      ![MiniLLMGuiEvents]::Shown($general) -or ![MiniLLMGuiEvents]::Shown($label) -or ![MiniLLMGuiEvents]::Shown($combo)) {
    throw "The settings drawer did not show '$GeneralCaption' and '$LanguageCaption'."
  }
  if ([MiniLLMGuiEvents]::ComboIndex($combo, 'English') -lt 0 -or
      [MiniLLMGuiEvents]::Send($combo, 0x147, 0) -ne [MiniLLMGuiEvents]::ComboIndex($combo, $ExpectedSelection)) {
    throw "The language selector did not show English and Deutsch with '$ExpectedSelection' selected."
  }
}

function Select-OtherChoice([IntPtr]$Combo) {
  $initial = [MiniLLMGuiEvents]::Send($Combo, 0x147, 0) # CB_GETCURSEL
  if ($initial -notin @(0, 1)) { throw "Unexpected initial combo box selection $initial." }
  $key = if ($initial -eq 0) { 0x28 } else { 0x26 }
  [void][MiniLLMGuiEvents]::Send($Combo, 0x100, $key) # WM_KEYDOWN triggers CBN_SELCHANGE.
  return 1 - $initial
}

function Close-Gui {
  [void][MiniLLMGuiEvents]::Send($guiState.Window, 0x10, 0) # WM_CLOSE
  if (!$guiState.Process.WaitForExit(5000) -or $guiState.Process.ExitCode -ne 0) { throw 'MiniLLMGui did not shut down cleanly.' }
  $guiState.Process.Dispose()
  $guiState.Process = $null
}

function Read-Workspace {
  return [IO.File]::ReadAllText($workspacePath) | ConvertFrom-Json
}

try {
  $env:APPDATA = $appData
  Start-Settings 'Settings' 'General' 'Install MiniLang module'
  Assert-GeneralSettings 'General' 'Language' 'English'
  if ([MiniLLMGuiEvents]::FindCombo($guiState.Window, 'Show live') -eq [IntPtr]::Zero) {
    throw 'The response display choices did not start in English.'
  }

  $language = [MiniLLMGuiEvents]::FindCombo($guiState.Window, 'Deutsch')
  [void](Select-OtherChoice $language)
  Assert-GeneralSettings 'Allgemein' 'Sprache' 'Deutsch'
  if ((Read-Workspace).guiLanguage -ne 'de') { throw 'The German language selection was not saved.' }

  $display = [MiniLLMGuiEvents]::FindCombo($guiState.Window, 'Live anzeigen')
  if ($display -eq [IntPtr]::Zero -or ![MiniLLMGuiEvents]::Shown($display)) {
    throw 'The localized response display selector was not visible.'
  }
  $selected = Select-OtherChoice $display
  if ([MiniLLMGuiEvents]::Send($display, 0x147, 0) -ne $selected -or
      (Read-Workspace).streamResponses -ne ($selected -eq 0)) {
    throw 'The response display selection was not saved.'
  }
  Close-Gui

  Start-Settings 'Einstellungen' 'Allgemein' 'MiniLang-Modul installieren'
  Assert-GeneralSettings 'Allgemein' 'Sprache' 'Deutsch'
  $language = [MiniLLMGuiEvents]::FindCombo($guiState.Window, 'Deutsch')
  [void](Select-OtherChoice $language)
  Assert-GeneralSettings 'General' 'Language' 'English'
  if ((Read-Workspace).guiLanguage -ne 'en') { throw 'The English language selection was not saved.' }
  Close-Gui

  Start-Settings 'Settings' 'General' 'Install MiniLang module'
  Assert-GeneralSettings 'General' 'Language' 'English'
  $display = [MiniLLMGuiEvents]::FindCombo($guiState.Window, 'Show live')
  if ($display -eq [IntPtr]::Zero -or [MiniLLMGuiEvents]::Send($display, 0x147, 0) -ne $selected) {
    throw 'The response display selection was lost after changing languages and restarting.'
  }
  Close-Gui
  Write-Output 'MiniLLMGui native settings, live language switching, and restart persistence passed.'
} finally {
  $env:APPDATA = $previousAppData
  if ($null -ne $guiState.Process) {
    if (!$guiState.Process.HasExited) { $guiState.Process.Kill() }
    $guiState.Process.Dispose()
  }
}
