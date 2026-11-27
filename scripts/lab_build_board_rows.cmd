@echo off
rem Routed ZedBoard build: lab_build_board_rows.cmd [rows] [vivado_settings_bat]
rem Writes build\board_rowsN.log and build\board_rowsN.exitcode when finished.
setlocal
set HYBRID_ROWS=%~1
if "%HYBRID_ROWS%"=="" set HYBRID_ROWS=1
set SETTINGS=%~2
if "%SETTINGS%"=="" set SETTINGS=C:\Xilinx\Vivado\2020.1\settings64.bat
cd /d "%~dp0.."
if exist build\board_rows%HYBRID_ROWS%.exitcode del build\board_rows%HYBRID_ROWS%.exitcode
call "%SETTINGS%"
call vivado -mode batch -nojournal -log build\board_rows%HYBRID_ROWS%.log -source scripts\build_board.tcl
> build\board_rows%HYBRID_ROWS%.exitcode echo %errorlevel%
