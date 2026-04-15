from __future__ import annotations

import shutil
from pathlib import Path

from docx import Document


def clear_document_body(doc: Document) -> None:
    body = doc._body._element  # type: ignore[attr-defined]
    for child in list(body):
        body.remove(child)


def add_para(doc: Document, text: str, style: str | None = None) -> None:
    p = doc.add_paragraph(text)
    if style:
        try:
            p.style = style
        except Exception:
            # 若模板没有该样式，则保留默认样式
            pass


def main() -> None:
    root = Path(r"C:\Users\Lenovo2022\Desktop\毕设\基于语义的低功耗传输方法设计")
    docx_path = root / "西北大学本科毕业论文.docx"
    if not docx_path.exists():
        # 兼容：目录里可能出现乱码文件名
        cands = list(root.glob("*.docx"))
        raise SystemExit(
            f"未找到 {docx_path}。\n当前目录 docx: {[c.name for c in cands]}"
        )

    backup_path = docx_path.with_name(docx_path.stem + "_bak.docx")
    if not backup_path.exists():
        shutil.copyfile(docx_path, backup_path)

    doc = Document(str(docx_path))
    clear_document_body(doc)

    # 封面/题目
    add_para(doc, "基于语义的低功耗传输方法设计", "Title")
    add_para(doc, "")
    add_para(doc, "（论文初稿：可后续自行修改补充）")
    add_para(doc, "")

    # 摘要
    add_para(doc, "摘  要", "Heading 1")
    add_para(
        doc,
        "随着物联网终端、移动边缘设备和低功耗无线网络的快速发展，传统“逐比特可靠传输”模式在带宽受限、能量受限场景中面临传输开销大、能耗高、时延波动明显等问题。"
        "本文围绕“基于语义的低功耗传输方法设计”开展研究，提出一种面向文本与图像的语义通信框架：发送端提取任务相关语义表示并进行紧凑编码；"
        "接收端完成语义解码与信息恢复，并通过相似度指标评估恢复质量。为增强无线传输鲁棒性，系统在反向散射链路抽象下引入分包校验与自动重传（ARQ）机制，"
        "并采用语义重要度驱动的自适应链路参数策略。实验与仿真结果表明，在保持可接受相似度的前提下，本文方法在传输量与能耗方面具有优势，"
        "在纯传输时延指标下亦展现出较好的潜力。"
    )
    add_para(doc, "关键词：语义通信；低功耗传输；反向散射；语义压缩；ARQ；图像量化")
    add_para(doc, "")

    # 目录占位
    add_para(doc, "目  录", "Heading 1")
    add_para(
        doc,
        "（请在 Word 中使用“引用 → 目录 → 自动目录”生成。以下为目录结构与标题层级，已按标题1/2/3写入正文。）"
    )
    add_para(doc, "")

    # 第一章 绪论
    add_para(doc, "第一章 绪论", "Heading 1")
    add_para(doc, "1.1 研究背景", "Heading 2")
    add_para(doc, "1.1.1 物联网设备低功耗传输需求", "Heading 3")
    add_para(
        doc,
        "物联网终端通常由电池或能量采集供能，通信模块往往是主要能耗来源之一。面对海量节点与频繁上报业务，若仍采用大载荷直传，将导致续航下降、维护成本上升。"
        "因此，面向物联网的低功耗传输需要在保证业务可用性的同时尽可能降低传输比特与重传开销。"
    )
    add_para(doc, "1.1.2 传统数据传输方法的不足", "Heading 3")
    add_para(
        doc,
        "传统通信系统以“正确还原比特”为目标，通常通过强纠错编码与多次重传提升可靠性。"
        "在低速率/弱信号链路中，这会带来显著时延和能耗开销；同时，很多业务并不需要逐比特无损恢复，过度可靠会造成资源浪费。"
    )
    add_para(doc, "1.1.3 语义通信的发展与应用", "Heading 3")
    add_para(
        doc,
        "语义通信强调传输“对任务有用的信息”，通过语义提取、语义编码与语义恢复减少冗余比特。"
        "近年来，任务导向通信、语义信息论与边缘智能的发展使语义通信从理论走向工程验证，在文本理解、图像检索与边缘推理等任务中展现潜力。"
    )

    add_para(doc, "1.2 研究意义", "Heading 2")
    add_para(doc, "1.2.1 理论意义", "Heading 3")
    add_para(
        doc,
        "本文从工程角度构建语义通信端到端链路，结合传输量、能耗、时延与相似度多指标评估，为语义通信在低功耗场景的建模与比较提供可复现参考。"
    )
    add_para(doc, "1.2.2 实践意义", "Heading 3")
    add_para(
        doc,
        "面向反向散射等低功耗链路，本文方法通过减少有效载荷并配合自适应重传策略，有望提升终端续航与系统容量，降低维护成本。"
    )

    add_para(doc, "1.3 国内外研究现状", "Heading 2")
    add_para(doc, "1.3.1 语义通信研究现状", "Heading 3")
    add_para(
        doc,
        "国外研究聚焦语义信息度量、任务导向端到端学习与多模态语义压缩；国内研究在语义通信系统原型、语义提取与边缘智能协同方面进展较快。"
        "总体来看，语义通信仍处于从“概念验证”走向“可部署系统”的阶段。"
    )
    add_para(doc, "1.3.2 低功耗传输技术研究现状", "Heading 3")
    add_para(
        doc,
        "低功耗通信方向包括数据压缩、功率控制、睡眠调度、反向散射与超低功耗协议等。"
        "现有工作多从链路层与协议层降低能耗，但在应用层语义冗余方面仍有进一步挖掘空间。"
    )
    add_para(doc, "1.3.3 存在的问题", "Heading 3")
    add_para(
        doc,
        "当前仍存在语义度量不统一、语义提取开销与终端能力不匹配、评估口径不一致（理想比特 vs 实际线路字节）等问题。"
        "此外，图像等高维数据的语义表示若设计不当，可能出现“语义包并不小”的反直觉现象。"
    )

    add_para(doc, "1.4 研究内容与组织结构", "Heading 2")
    add_para(doc, "1.4.1 主要研究内容", "Heading 3")
    add_para(
        doc,
        "本文主要研究内容包括：文本与图像语义提取与编码方法设计；反向散射信道下分包校验与ARQ机制；"
        "语义重要度驱动的链路自适应策略；以及多指标对比实验与结果分析。"
    )
    add_para(doc, "1.4.2 论文组织结构", "Heading 3")
    add_para(
        doc,
        "本文共分六章：第一章绪论；第二章相关技术概述；第三章系统设计；第四章方法实现；第五章实验与结果分析；第六章总结与展望。"
    )

    # 第二章
    add_para(doc, "第二章 相关技术概述", "Heading 1")
    add_para(doc, "2.1 语义通信基础", "Heading 2")
    add_para(doc, "2.1.1 语义通信的概念", "Heading 3")
    add_para(doc, "语义通信区别于传统通信，目标是使接收端获得对任务有用的含义信息，而不是逐比特复制原始数据。")
    add_para(doc, "2.1.2 语义信息论基础", "Heading 3")
    add_para(doc, "语义信息论尝试刻画“意义”的信息量与任务相关性，为语义压缩、语义失真与性能上界分析提供理论依据。")
    add_para(doc, "2.1.3 语义通信系统模型", "Heading 3")
    add_para(doc, "典型模型包含语义编码器、信道编码器、语义解码器与任务执行器，并通过语义失真或任务损失函数进行优化。")

    add_para(doc, "2.2 低功耗传输技术", "Heading 2")
    add_para(doc, "2.2.1 数据压缩技术", "Heading 3")
    add_para(doc, "压缩通过去除统计冗余降低传输比特，常见包括无损/有损压缩、字典编码、量化与特征压缩等。")
    add_para(doc, "2.2.2 功率控制技术", "Heading 3")
    add_para(doc, "功率控制通过根据信道状态与业务重要度调整发射功率，在可靠性与能耗之间进行权衡。")
    add_para(doc, "2.2.3 睡眠调度机制", "Heading 3")
    add_para(doc, "睡眠调度通过周期性休眠降低待机功耗，但需处理唤醒时延与数据积压问题。")

    add_para(doc, "2.3 语义提取技术", "Heading 2")
    add_para(doc, "2.3.1 特征提取方法", "Heading 3")
    add_para(doc, "文本可通过关键词、主题、句向量等表示语义；图像可通过调色板、局部特征或深度特征表示语义。")
    add_para(doc, "2.3.2 深度学习在语义提取中的应用", "Heading 3")
    add_para(doc, "深度模型可学习端到端语义表示，但计算与存储开销较大，需结合边缘设备能力进行取舍。")
    add_para(doc, "2.3.3 轻量级语义提取方法", "Heading 3")
    add_para(doc, "轻量方法强调低算力可部署，如规则抽取、浅层统计方法、量化特征与小模型推理等。")

    # 第三章
    add_para(doc, "第三章 基于语义的低功耗传输系统设计", "Heading 1")
    add_para(doc, "3.1 系统需求分析", "Heading 2")
    add_para(doc, "3.1.1 功能需求", "Heading 3")
    add_para(doc, "系统需支持文本与图像输入、语义提取与编码、无线信道传输、接收端恢复与相似度评估，并提供结果可视化。")
    add_para(doc, "3.1.2 性能需求", "Heading 3")
    add_para(doc, "在保证可接受相似度的条件下，尽可能降低传输量、能耗与纯传输时延，同时具备一定抗误码能力。")
    add_para(doc, "3.1.3 约束条件", "Heading 3")
    add_para(doc, "考虑终端算力、内存与链路速率受限；同时信道存在丢包与误码，需通过轻量机制提升鲁棒性。")

    add_para(doc, "3.2 系统总体架构设计", "Heading 2")
    add_para(doc, "3.2.1 系统架构", "Heading 3")
    add_para(doc, "总体架构包含语义提取、语义编码、信道传输、语义解码、质量评估与可视化模块。")
    add_para(doc, "3.2.2 功能模块划分", "Heading 3")
    add_para(doc, "按数据流划分为：输入预处理→语义提取→语义载荷封装→分包ARQ→接收重组→恢复与评估。")
    add_para(doc, "3.2.3 数据流程设计", "Heading 3")
    add_para(doc, "文本以关键词/向量为主载荷；图像以量化调色板与索引图为载荷；基线方法传输原始UTF-8或原始像素字节。")

    add_para(doc, "3.3 语义提取模块设计", "Heading 2")
    add_para(doc, "3.3.1 语义提取方案", "Heading 3")
    add_para(doc, "文本：关键词抽取与句向量；图像：颜色量化调色板与索引表达（可调精度）。")
    add_para(doc, "3.3.2 语义表示方法", "Heading 3")
    add_para(doc, "语义表示需兼顾紧凑性与可恢复性：文本强调任务相关词汇；图像强调可控失真下的低比特表达。")
    add_para(doc, "3.3.3 轻量级提取算法设计", "Heading 3")
    add_para(doc, "在可部署约束下，优先采用规则/统计方法与量化策略，必要时引入可选的模型增强路径。")

    add_para(doc, "3.4 语义编码模块设计", "Heading 2")
    add_para(doc, "3.4.1 编码方案设计", "Heading 3")
    add_para(doc, "通过结构化载荷封装将语义表示与必要元数据一起发送，接收端据此解码恢复。")
    add_para(doc, "3.4.2 压缩算法设计", "Heading 3")
    add_para(doc, "文本通过只发送关键词/向量降低比特；图像通过量化与自适应索引位宽降低线路字节。")
    add_para(doc, "3.4.3 编码参数优化", "Heading 3")
    add_para(doc, "编码参数（如图像量化级数、关键词数量）需在相似度与传输开销之间做权衡，可通过实验确定默认设置。")

    add_para(doc, "3.5 功耗优化策略设计", "Heading 2")
    add_para(doc, "3.5.1 传输功率控制策略", "Heading 3")
    add_para(doc, "根据信息重要度设置发射功率缩放，高重要度更可靠，低重要度更节能。")
    add_para(doc, "3.5.2 传输时机选择策略", "Heading 3")
    add_para(doc, "可结合业务周期与信道状态选择发送时机，减少无效重传。本文以统一ARQ机制为主，留作扩展。")
    add_para(doc, "3.5.3 功耗优化模型", "Heading 3")
    add_para(doc, "将能耗近似为“比特量×功率缩放×发送次数”，并通过对比实验验证节能效果。")

    # 第四章
    add_para(doc, "第四章 方法实现", "Heading 1")
    add_para(doc, "4.1 语义提取算法实现", "Heading 2")
    add_para(doc, "4.1.1 算法设计", "Heading 3")
    add_para(doc, "文本实现关键词抽取与向量表示；图像实现颜色量化、调色板构建与索引类型自适应。")
    add_para(doc, "4.1.2 算法流程", "Heading 3")
    add_para(doc, "包括输入预处理→语义提取→载荷封装→发送与重传→接收解码→相似度评估。")
    add_para(doc, "4.1.3 关键参数设置", "Heading 3")
    add_para(doc, "图像量化级数、分包大小、重传上限与链路比特率等为关键参数，可在实验中进行敏感性分析。")

    add_para(doc, "4.2 语义编码算法实现", "Heading 2")
    add_para(doc, "4.2.1 编码算法设计", "Heading 3")
    add_para(doc, "采用结构体封装语义字段，便于序列化传输与接收端解析。")
    add_para(doc, "4.2.2 压缩算法实现", "Heading 3")
    add_para(doc, "文本只发送关键词与向量；图像通过量化减少调色板规模，并降低索引位宽。")
    add_para(doc, "4.2.3 编码效率优化", "Heading 3")
    add_para(doc, "通过减少元数据冗余、选择更紧凑的数据类型来降低线路字节数。")

    add_para(doc, "4.3 语义解码算法实现", "Heading 2")
    add_para(doc, "4.3.1 解码算法设计", "Heading 3")
    add_para(doc, "接收端解析载荷字段，文本执行关键词到句子恢复；图像根据调色板与索引重建近似图像。")
    add_para(doc, "4.3.2 信息恢复方法", "Heading 3")
    add_para(doc, "文本采用规则/模型辅助恢复；图像采用查表恢复。")
    add_para(doc, "4.3.3 错误处理机制", "Heading 3")
    add_para(doc, "通过分包校验与ARQ重传避免静默错误；若超过上限则触发回退策略或判定失败。")

    add_para(doc, "4.4 系统整体实现", "Heading 2")
    add_para(doc, "4.4.1 模块集成", "Heading 3")
    add_para(doc, "将语义提取、编码、信道与可视化模块集成为可运行流程。")
    add_para(doc, "4.4.2 接口设计", "Heading 3")
    add_para(doc, "提供文本/图片入口，统一输出传输量、能耗、时延与相似度对比结果。")
    add_para(doc, "4.4.3 实现难点与解决方案", "Heading 3")
    add_para(doc, "图像语义包大小与真实线路字节不一致是关键问题，通过量化与索引类型自适应有效解决。")

    # 第五章
    add_para(doc, "第五章 实验与结果分析", "Heading 1")
    add_para(doc, "5.1 实验环境搭建", "Heading 2")
    add_para(doc, "5.1.1 硬件平台", "Heading 3")
    add_para(doc, "本文以通用PC为开发与仿真平台；如有实际硬件测试，可在此补充具体型号与测量仪器。")
    add_para(doc, "5.1.2 软件环境", "Heading 3")
    add_para(doc, "采用 MATLAB 进行系统实现与可视化；部分语义处理可调用外部脚本/工具链。")
    add_para(doc, "5.1.3 实验参数设置", "Heading 3")
    add_para(doc, "包含丢包率、误码率、ARQ重传上限、分包大小与比特率等。建议在定稿时给出表格。")

    add_para(doc, "5.2 仿真实验", "Heading 2")
    add_para(doc, "5.2.1 仿真平台搭建", "Heading 3")
    add_para(doc, "通过随机丢包/误码与ARQ机制模拟反向散射链路，并记录重传次数与传输指标。")
    add_para(doc, "5.2.2 仿真实验设计", "Heading 3")
    add_para(doc, "分别对文本与图像场景进行对照实验，保持信道参数一致，比较语义方法与基线方法。")
    add_para(doc, "5.2.3 仿真结果分析", "Heading 3")
    add_para(doc, "从传输量、能耗、纯传输时延与相似度四指标分析语义方法优势，并讨论不同参数下的权衡。")

    add_para(doc, "5.3 实际测试实验", "Heading 2")
    add_para(doc, "5.3.1 测试场景设计", "Heading 3")
    add_para(doc, "如开展硬件测试，可描述节点距离、环境干扰与业务负载；当前版本可先以仿真为主。")
    add_para(doc, "5.3.2 功耗测试", "Heading 3")
    add_para(doc, "给出功耗测量方法（电流采样/功率计）与统计口径（平均/峰值/每bit能耗）。")
    add_para(doc, "5.3.3 传输性能测试", "Heading 3")
    add_para(doc, "给出丢包率、重传次数、端到端时延等统计结果，并与仿真对照。")

    add_para(doc, "5.4 结果对比分析", "Heading 2")
    add_para(doc, "5.4.1 与传统方法对比", "Heading 3")
    add_para(doc, "总结语义方法相对于原始直传在各指标上的提升幅度（建议填入你的图表数字）。")
    add_para(doc, "5.4.2 性能评估", "Heading 3")
    add_para(doc, "从效率（传输量/能耗/时延）与质量（相似度）两个维度评估，并给出权衡结论。")
    add_para(doc, "5.4.3 结果讨论", "Heading 3")
    add_para(doc, "讨论影响因素：语义表示设计、量化级数、信道条件、ARQ策略以及处理开销等。")

    # 第六章
    add_para(doc, "第六章 总结与展望", "Heading 1")
    add_para(
        doc,
        "本文提出并实现了基于语义的低功耗传输方法。通过构建文本与图像双场景的端到端链路，并在统一的反向散射信道抽象下引入分包校验与ARQ机制，"
        "本文验证了语义通信在降低传输量与能耗、改善纯传输时延方面的可行性。"
        "未来可进一步研究任务驱动的自适应语义编码、结合硬件实测的能耗模型以及跨模态语义协同传输等方向。"
    )

    # 参考文献占位
    add_para(doc, "参考文献（待补充）", "Heading 1")
    add_para(doc, "[1] Shannon C E. A Mathematical Theory of Communication.")
    add_para(doc, "[2] Carnap R, Bar-Hillel Y. An Outline of a Theory of Semantic Information.")
    add_para(doc, "[3] 语义通信与任务导向通信相关综述与代表性论文（请按学校格式补全）。")
    add_para(doc, "[4] 反向散射通信与低功耗网络相关代表性论文（请按学校格式补全）。")

    doc.save(str(docx_path))
    print(f"已写入：{docx_path}")
    print(f"已备份：{backup_path}")


if __name__ == "__main__":
    main()

