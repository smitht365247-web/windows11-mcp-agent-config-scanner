========================================================================
  Windows 11 AI Coding Agent & MCP Config Health Scanner (v1.1 r3)
========================================================================

Just unzip this folder and double-click RUN_MCP_SCANNER.bat - 100%
read-only, zero secret leaks, and no coding required.

- Checks the global MCP config files for Claude Desktop, Claude Code
  (including per-project servers in .claude.json), Cursor, Windsurf,
  VS Code and Cline, plus whether node, npx, uvx, python, git and odr.exe
  are installed.
- Config files are read only to count servers. API keys and other values
  are never printed or saved in the report.
- "python=MISSING (only the Microsoft Store shortcut)" means Windows'
  built-in python.exe shortcut was found but Python itself is not
  installed.
- Press Enter to save the report in this folder, or paste another folder.
  If the folder cannot be written to, the report goes to
  Documents\MCP-Config-Audit.

------------------------------------------------------------------------
WINDOWS SMARTSCREEN UNBLOCK INSTRUCTIONS
------------------------------------------------------------------------
Because .bat and .ps1 files downloaded from the internet are unsigned,
Windows SmartScreen may show "Windows protected your PC" on first run:
  Option A: Click "More info" -> "Run anyway".
  Option B: Right-click the downloaded .zip file BEFORE extracting ->
            Properties -> check "Unblock" -> Apply / OK -> then extract.
