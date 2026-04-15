@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo ========================================
echo 安装 python_semantic 所需依赖 (yake, jieba)
echo ========================================
where python >nul 2>&1
if errorlevel 1 (
    echo [错误] 未在 PATH 中找到 python。请先安装 Python 3.9-3.11 并勾选 Add to PATH。
    pause
    exit /b 1
)
python --version
python -m pip install --upgrade pip
python -m pip install -r "%~dp0python_semantic\requirements.txt"
if errorlevel 1 (
    echo [错误] pip 安装失败。
    pause
    exit /b 1
)
echo.
echo [完成] 可在 MATLAB 中设置: pyversion('本机python.exe路径') 后运行 untitled.m
pause
