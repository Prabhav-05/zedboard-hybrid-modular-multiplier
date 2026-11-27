@echo off
rem Board-wrapper XSim check (behavioral clock stub): run_board_xsim.cmd [rows] [vivado_settings_bat]
rem Writes reports\board_wrapper_results_rowsN.json on PASS.
setlocal
set ROWS=%~1
if "%ROWS%"=="" set ROWS=1
set SETTINGS=%~2
if "%SETTINGS%"=="" set SETTINGS=C:\Xilinx\Vivado\2020.1\settings64.bat
cd /d "%~dp0.."
set ROOT=%CD%
set RUN=%ROOT%\build\xsim_board_rows%ROWS%
if exist "%RUN%" rmdir /s /q "%RUN%"
mkdir "%RUN%\generated" "%RUN%\reports"
xcopy /q /y "%ROOT%\generated\*" "%RUN%\generated\" >nul
set OPENSSL_ia32cap=:~0x20000000
call "%SETTINGS%"
if errorlevel 1 exit /b %errorlevel%
cd /d "%RUN%"
call xvlog -sv -work xil_defaultlib -i "%ROOT%" "%ROOT%\generated\hybrid_constants_pkg.sv" "%ROOT%\rtl\wide_add.sv" "%ROOT%\rtl\row_mul.sv" "%ROOT%\rtl\product_stage.sv" "%ROOT%\rtl\folding_stage.sv" "%ROOT%\rtl\table_fine_stage.sv" "%ROOT%\rtl\hybrid_modmul_1024.sv" "%ROOT%\rtl\zedboard_selftest.sv" "%ROOT%\sim\tb_zedboard_selftest.sv"
if errorlevel 1 exit /b %errorlevel%
call xelab xil_defaultlib.tb_zedboard_selftest -s board_rows%ROWS% --timescale 1ns/1ps --mt off -generic_top "ROWS_PER_CYCLE=%ROWS%"
if errorlevel 1 exit /b %errorlevel%
call xsim board_rows%ROWS% -runall -log xsim.log
if errorlevel 1 exit /b %errorlevel%
if not exist reports\board_wrapper_results.json exit /b 1
copy /y reports\board_wrapper_results.json "%ROOT%\reports\board_wrapper_results_rows%ROWS%.json" >nul
exit /b 0
