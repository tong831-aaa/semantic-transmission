# 基于语义的低功耗传输方法设计 — 交付包说明

本压缩包为 MATLAB 仿真主工程 + Python 语义脚本。**文本与图像**统一从 `untitled.m` 入口运行。  
**无法内置的软件**（需接收方自行安装）：MATLAB、Python 解释器、Ollama（若要用本地大模型）。

---

## 1. 目录结构

```
基于语义的低功耗传输方法设计/
├── README.md                 ← 本说明
├── install_python_deps.bat   ← Windows 下一键安装 Python 依赖（yake、jieba）
├── untitled.m                ← 主程序：在 MATLAB 中打开并运行（F5）
├── test_python_semantic.m   ← 可选：检测 Python / 关键词 / Ollama 成句
├── python_semantic/          ← Python 语义提取与 Ollama 调用
│   ├── requirements.txt
│   ├── semantic_extract.py
│   ├── llm_extract.py
│   ├── llm_recovery.py
│   └── ollama_utils.py
├── docs/
│   └── 文本语义传输_代码框架_untitled.html
└── examples/                 ← 示例 txt，文本实验可选用
    ├── 英文示例.txt
    ├── 文本.txt
    └── 文本2.txt
```

**重要：** 请勿改动 `python_semantic` 与 `untitled.m` 的相对位置；代码用 `mfilename('fullpath')` 自动定位 `python_semantic`。

---

## 2. 环境要求

| 组件 | 说明 |
|------|------|
| MATLAB | 建议 **R2023b**（与 Python 接口已验证）。需可用 **`pyversion`**。图像链路需 **Image Processing Toolbox**（`imread` 等）。 |
| Python | **64 位 3.9～3.11**（与 MATLAB 文档一致；勿用 3.14 作主解释器）。安装时勾选 **Add to PATH** 便于排查。 |
| Python 包 | 见 `python_semantic/requirements.txt`：**yake**、**jieba**。可用本包内 `install_python_deps.bat` 安装。 |
| Ollama（可选） | 用于 **LLM 抽词**与**接收端成句**。从官网安装：<https://ollama.com> ，并执行 `ollama pull llama3.2`（或自行设环境变量 `OLLAMA_MODEL`）。**未安装时**程序会回退 **YAKE/jieba** 与 **英文模板**，仍可跑通仿真。 |

---

## 3. 新电脑上的推荐步骤

1. 解压本文件夹到**任意英文或中文路径**（路径中尽量不要有奇怪权限问题）。  
2. 安装 **MATLAB**、**Python 3.11 x64**（若尚未安装）。  
3. 双击运行 **`install_python_deps.bat`**（或在 CMD 中：`python -m pip install -r python_semantic\requirements.txt`）。  
4. **首次**打开 MATLAB，**在任意 `py.*` 调用之前**执行（路径改为本机 `python.exe`）：  
   ```matlab
   pyversion('C:\Path\To\Python311\python.exe')
   pyversion
   ```  
   若提示 Python 已加载无法更改，请**重启 MATLAB** 后第一条命令再执行 `pyversion`。  
5. 在 MATLAB 中打开 **`untitled.m`**，点击**运行**。按菜单选择**图片**或**文本**。  
6. （可选）安装并启动 **Ollama**，拉取模型后文本链路可获得 LLM 抽词与成句；否则自动降级。

### 关闭 LLM（仅用传统关键词 + 模板）

在 MATLAB 中先于 `untitled` 执行：

```matlab
setenv('SEMANTIC_USE_LLM_EXTRACT','0')
```

接收端关闭 LLM 成句：需改 `untitled.m` 内 `decode_text_semantics(recv_struct, raw_text, false)` 或在副本中修改（第三参 `use_llm`）。

---

## 4. 常见问题

- **`No module named 'jieba'` / `'yake'`**  
  用 `install_python_deps.bat` 安装；若使用 `pip install --user`，需保证 MATLAB 所用 Python 能加载用户目录（本工程 `prepare_python_semantic_path` 已尝试插入用户 `site-packages`）。

- **`pyversion` 无效路径**  
  使用 `py -3.11 -c "import sys; print(sys.executable)"`（Windows）查看真实 `python.exe` 路径。

- **Ollama 连接失败**  
  不影响整体运行；仅失去 LLM 能力。检查本机 `http://127.0.0.1:11434` 是否可访问、防火墙是否拦截。

---

## 5. 文档

- `docs/文本语义传输_代码框架_untitled.html`：文本子系统结构与函数索引；可用浏览器打开，打印为 PDF。

---

## 6. 版权与引用

本包为毕业设计/课程设计交付用途；第三方库（yake、jieba、Ollama 及所拉取模型）遵循其各自许可证。
