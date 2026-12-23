@echo off
rem ============================================================
rem  Strata 绿色版一键构建（Windows）
rem  产物：dist\Strata-Portable\   启动方式：双击其中的 启动Strata.cmd（复用已装好的引擎与模型）
rem  可选参数：wheelhouse 目录（同时重打 control 组件）
rem ============================================================
chcp 936 >nul
setlocal enabledelayedexpansion
cd /d "%~dp0"
set "ROOT=%~dp0"
set "PATH=%USERPROFILE%\.cargo\bin;%PATH%"
set "npm_config_registry=https://registry.npmmirror.com"
set "RUSTUP_DIST_SERVER=https://rsproxy.cn"
set "OUT=%ROOT%dist\Strata-Portable"
set "WHEELHOUSE=%~1"
set "RELEASE=%ROOT%app\desktop\src-tauri\target\release"

where cargo >nul 2>nul || (echo [错误] 找不到 cargo，请先安装 Rust 工具链。& goto :err)
where node  >nul 2>nul || (echo [错误] 找不到 node，请先安装 Node.js。& goto :err)

echo [1/6] 前端依赖与构建
pushd "%ROOT%app\host"
call npm ci --no-audit --no-fund || goto :err
call npm run build                  || goto :err
popd

echo [2/6] Tauri CLI
pushd "%ROOT%app\desktop"
if not exist node_modules call npm install --no-audit --no-fund || goto :err
if not exist node_modules\@tauri-apps\cli-win32-x64-msvc call npm install --no-save @tauri-apps/cli-win32-x64-msvc@2.12.3 --no-audit --no-fund || goto :err

echo [3/6] 私有 Node 运行时
if not exist "%ROOT%app\desktop\src-tauri\resources\node\node.exe" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%app\desktop\scripts\fetch-node.ps1" || goto :err
)

echo [4/6] 编译 Tauri 外壳（不生成安装包）
call npx tauri build --no-bundle || goto :err
popd

echo [5/6] control 组件（Python 运行时 + 命令行）
if defined WHEELHOUSE (
  python "%ROOT%app\desktop\scripts\stage-control.py" --wheelhouse "%WHEELHOUSE%" || goto :err
) else (
  echo     未给 wheelhouse 参数，沿用已有的 resources\control
)

echo [6/6] 组装绿色版
if not exist "%OUT%" md "%OUT%"
if not exist "%OUT%\host" md "%OUT%\host"
if not exist "%OUT%\node" md "%OUT%\node"
robocopy "%RELEASE%" "%OUT%" strata-desktop.exe /NJH /NJS /NDL /NC /NS >nul
robocopy "%ROOT%app\host\dist"   "%OUT%\host\dist"   /MIR /NJH /NJS /NDL /NC /NS >nul
robocopy "%ROOT%app\host\server" "%OUT%\host\server" /MIR /NJH /NJS /NDL /NC /NS >nul
copy /y "%ROOT%app\host\package.json" "%OUT%\host\package.json" >nul
robocopy "%ROOT%app\desktop\src-tauri\resources\node" "%OUT%\node" node.exe /NJH /NJS /NDL /NC /NS >nul
if exist "%ROOT%app\desktop\src-tauri\resources\control" robocopy "%ROOT%app\desktop\src-tauri\resources\control" "%OUT%\control" /MIR /NJH /NJS /NDL /NC /NS >nul
if not exist "%OUT%\harness" md "%OUT%\harness"
if not exist "%OUT%\engine-bundle" md "%OUT%\engine-bundle"
for %%D in (data models workspace) do if not exist "%OUT%\%%D" md "%OUT%\%%D"

rem 绿色启动器（纯 ASCII，避免代码页问题）：
rem   启动Strata.cmd          -> 复用本机已安装的 Strata：引擎、模型、设置、会话全部沿用
rem   启动Strata-独立环境.cmd -> 数据/组件/模型/工作区都留在本目录，适合拷到别的机器
(
  echo @echo off
  echo rem Strata portable launcher: reuse the engine, models and setup of the Strata already installed on this PC.
  echo setlocal
  echo cd /d "%%~dp0"
  echo set "STRATA_COMPONENTS_DIR=%%LOCALAPPDATA%%\Strata\components"
  echo start "" "%%~dp0strata-desktop.exe"
  echo endlocal
) > "%OUT%\启动Strata.cmd"

(
  echo @echo off
  echo rem Strata portable launcher: keep data, components, models and workspace inside this folder.
  echo setlocal
  echo cd /d "%%~dp0"
  echo set "STRATA_DATA_DIR=%%~dp0data"
  echo set "STRATA_COMPONENTS_DIR=%%~dp0data\components"
  echo set "STRATA_MODELS_DIR=%%~dp0models"
  echo set "STRATA_WORKSPACE=%%~dp0workspace"
  echo start "" "%%~dp0strata-desktop.exe"
  echo endlocal
) > "%OUT%\启动Strata-独立环境.cmd"

echo.
echo 构建完成：%OUT%
echo 自检：cd /d "%OUT%" 然后 strata-desktop.exe --self-test=selftest.json
echo 启动：双击 "%OUT%\启动Strata.cmd"
echo.
pause
exit /b 0

:err
echo.
echo *** 构建失败（退出码 %ERRORLEVEL%），上面最后几行就是原因 ***
echo.
pause
exit /b 1
