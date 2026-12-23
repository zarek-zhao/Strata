@echo off
chcp 936 >nul
setlocal
cd /d "%~dp0"
echo ==========================================================
echo   同步上游最新代码，并把自定义分支推回你的 fork
echo   上游 Niko1221/Strata -^> 本地 main -^> custom/portable-build
echo ==========================================================
echo.
where git >nul 2>nul || (echo [错误] 找不到 git 命令。 & goto :end)

echo [1/4] 取上游最新 main（只取提交和文件树，不取文件内容，通常 1-2 秒）
git -c http.version=HTTP/1.1 fetch --filter=blob:none --no-tags origin main
if errorlevel 1 (
  echo [失败] 拉不到上游，多半是网络被重置。过一会儿再双击本脚本。
  goto :end
)
git log -1 --format="      上游最新: %%h %%s" origin/main

echo [2/4] 本地 main 指到上游最新
git branch -f main origin/main

echo.
echo 当前分支: 
git rev-parse --abbrev-ref HEAD
echo [3/4] 把你的提交搬到最新上游之上（rebase）
git rebase main
if errorlevel 1 (
  echo.
  echo [有冲突] 上面列出的文件需要手动合一下：
  echo    1. 打开冲突文件，把 ^<^<^<^<^<^<^< / ======= / ^>^>^>^>^>^>^> 三段改成你要的最终内容
  echo    2. git add 那个文件
  echo    3. git rebase --continue    （反复直到提示 success）
  echo    想放弃这次同步、回到原样:   git rebase --abort
  goto :end
)

echo [4/4] 推回你的 fork
git push fork main
git push --force-with-lease fork custom/portable-build
if errorlevel 1 (
  echo.
  echo [失败] 推送没成功。代码已经在本地最新上游之上了，可以晚点单独执行：
  echo        git push fork main
  echo        git push -f fork custom/portable-build
  echo    或者用兜底脚本:  pwsh -File 推送到fork.ps1 -Message "同步上游"
  goto :end
)

echo.
echo 完成：custom/portable-build 已建在最新上游之上，本地和 fork 都更新了。
echo 如果这次跨了版本（例如 0.2.40 到 0.2.41），重新编译绿色版：双击 构建绿色版.cmd
:end
echo.
pause