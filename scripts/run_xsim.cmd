@echo off
rem Standalone XSim regression: run_xsim.cmd [rows] [vivado_settings_bat]
rem   rows: 1 (default) or 2. Runs from a private build folder; writes
rem   reports\rtl_results_rowsN.json and reports\xsim_rowsN.log on PASS.
setlocal
set ROWS=%~1
if "%ROWS%"=="" set ROWS=1
set SETTINGS=%~2
if "%SETTINGS%"=="" set SETTINGS=C:\Xilinx\Vivado\2020.1\settings64.bat
cd /d "%~dp0.."
set ROOT=%CD%
set RUN=%ROOT%\build\xsim_rows%ROWS%
if exist "%RUN%" rmdir /s /q "%RUN%"
mkdir "%RUN%\generated" "%RUN%\reports"
xcopy /q /y "%ROOT%\generated\*" "%RUN%\generated\" >nul
rem Process-local workaround for old OpenSSL on newer Intel CPUs.
set OPENSSL_ia32cap=:~0x20000000
call "%SETTINGS%"
if errorlevel 1 exit /b %errorlevel%
cd /d "%RUN%"
call xvlog -sv -work xil_defaultlib -i "%ROOT%" "%ROOT%\generated\hybrid_constants_pkg.sv" "%ROOT%\rtl\wide_add.sv" "%ROOT%\rtl\row_mul.sv" "%ROOT%\rtl\product_stage.sv" "%ROOT%\rtl\folding_stage.sv" "%ROOT%\rtl\table_fine_stage.sv" "%ROOT%\rtl\hybrid_modmul_1024.sv" "%ROOT%\sim\tb_hybrid_modmul.sv"
if errorlevel 1 exit /b %errorlevel%
call xelab xil_defaultlib.tb_hybrid_modmul -s hybrid_rows%ROWS% --timescale 1ns/1ps --mt off -generic_top "ROWS_PER_CYCLE=%ROWS%"
if errorlevel 1 exit /b %errorlevel%
call xsim hybrid_rows%ROWS% -runall -log xsim.log
if errorlevel 1 exit /b %errorlevel%
if not exist reports\rtl_results.json exit /b 1
findstr /c:"PASS: " xsim.log >nul
if errorlevel 1 exit /b 1
copy /y reports\rtl_results.json "%ROOT%\reports\rtl_results_rows%ROWS%.json" >nul
copy /y xsim.log "%ROOT%\reports\xsim_rows%ROWS%.log" >nul
exit /b 0
