# -*- coding: utf-8 -*-
"""生成《untitled.m 全流程逻辑与函数作用说明》PDF。"""
from pathlib import Path

import matplotlib.pyplot as plt
import matplotlib.patches as mpatches
from matplotlib.backends.backend_pdf import PdfPages

plt.rcParams["font.sans-serif"] = ["Microsoft YaHei", "SimHei", "DejaVu Sans"]
plt.rcParams["axes.unicode_minus"] = False

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "语义通信_完整代码逻辑说明.pdf"


def _new_page(title: str):
    fig, ax = plt.subplots(figsize=(11.69, 8.27))  # A4 横向
    ax.axis("off")
    fig.suptitle(title, fontsize=14, fontweight="bold", y=0.97)
    return fig, ax


def add_overview(pdf):
    fig, ax = _new_page("语义通信主程序逻辑总览（untitled.m）")
    text = (
        "1) 统一入口：run_unified_demo\n"
        "   - 选择图片链路或文本链路，进入对应主流程。\n\n"
        "2) 图片链路：run_image_lossless_pipeline\n"
        "   - 图像语义提取（调色板+索引）\n"
        "   - 语义编码与反向散射传输（误码/丢包/ARQ）\n"
        "   - 解码重建与指标统计（PSNR、比特、能耗、时延）\n\n"
        "3) 文本链路：run_text_pipeline\n"
        "   - 文本语义提取（规则抽取优先，Python 增强可选）\n"
        "   - 语义编码（关键词打包 + sent_vec + emb_q）\n"
        "   - 反向散射传输（同一信道模型、同一ARQ框架）\n"
        "   - 语义恢复（优先原文抽取式重组，避免杜撰）\n"
        "   - 文本相似度、联合得分、三目标可视化\n\n"
        "4) 关键设计原则\n"
        "   - 保真优先：先保证语义不偏差，再做可选润色。\n"
        "   - 纠错优先：小数保护、词形对齐、误码纠正。\n"
        "   - 一致对照：原始传输与语义传输采用同信道同ARQ，保证可比性。"
    )
    ax.text(0.04, 0.90, text, va="top", fontsize=11, linespacing=1.5)
    pdf.savefig(fig, bbox_inches="tight")
    plt.close(fig)


def add_flow(pdf):
    fig, ax = _new_page("文本语义链路（提取-编码-传输-恢复）")
    text = (
        "A. 提取阶段 extract_text_semantics\n"
        "   - 计算 tokens、num_tokens、Kmax\n"
        "   - 调 Python extract_keywords（规则抽取优先，LLM可选并集）\n"
        "   - 对齐与纠错：snap_keywords_to_source / normalize_semantic_keywords /\n"
        "     merge_split_decimals_with_source\n"
        "   - 可选 embedding：extract_embedding_via_python\n\n"
        "B. 编码阶段 encode_text_semantics\n"
        "   - 关键词按 RS(char(30)) 拼接并 UTF-8 打包到 kw_packed\n"
        "   - 附带 sent_vec 与 emb_q\n\n"
        "C. 传输阶段 text_channel_send_arq + backscatter_send_with_fallback\n"
        "   - BER 比特翻转、丢包、校验、ARQ 重传\n\n"
        "D. 恢复阶段 decode_text_semantics\n"
        "   - 反打包关键词并纠错\n"
        "   - 若有 ref_text：reconstruct_text_from_reference（抽取式重组）\n"
        "   - 否则：build_english_sentence_from_keywords（保守重建）\n"
        "   - 可选：polish_text_via_llm（保守语法润色，默认关闭）\n\n"
        "E. 评估阶段\n"
        "   - text_similarity_charwise + token_jaccard_ref_rec + embedding 相似度融合\n"
        "   - compute_energy_latency_stats + show_tri_objective_result"
    )
    ax.text(0.04, 0.92, text, va="top", fontsize=10.8, linespacing=1.5)
    pdf.savefig(fig, bbox_inches="tight")
    plt.close(fig)


def add_tree_view(pdf):
    fig, ax = _new_page("代码树状图（结构分层）")
    txt = (
        "untitled.m\n"
        "├─ 入口层\n"
        "│  ├─ run_unified_demo\n"
        "│  ├─ run_text_demo\n"
        "│  └─ run_image_demo\n"
        "├─ 文本主链路\n"
        "│  ├─ run_text_pipeline\n"
        "│  ├─ extract_text_semantics\n"
        "│  │  ├─ extract_keywords_via_python\n"
        "│  │  ├─ snap_keywords_to_source\n"
        "│  │  └─ merge_split_decimals_with_source\n"
        "│  ├─ encode_text_semantics\n"
        "│  ├─ text_channel_send_arq / text_channel_corrupt_once\n"
        "│  ├─ decode_text_semantics\n"
        "│  │  ├─ reconstruct_text_from_reference\n"
        "│  │  ├─ build_english_sentence_from_keywords\n"
        "│  │  └─ polish_text_via_llm (可选)\n"
        "│  └─ 相似度与统计\n"
        "│     ├─ text_similarity_charwise\n"
        "│     ├─ token_jaccard_ref_rec\n"
        "│     └─ compute_energy_latency_stats\n"
        "├─ 图片主链路\n"
        "│  ├─ run_image_lossless_pipeline\n"
        "│  ├─ extract_img_semantics_lossless\n"
        "│  ├─ encode_img_semantics_packet / decode_img_semantics_packet\n"
        "│  └─ backscatter_send_with_fallback\n"
        "└─ 公共支撑\n"
        "   ├─ checksum_u32_from_struct / checksum_u32_from_bytes\n"
        "   ├─ split_into_clauses / tokenize_mixed_tokens\n"
        "   └─ show_text_result_popup / show_tri_objective_result"
    )
    ax.text(0.05, 0.93, txt, va="top", family="monospace", fontsize=10.5, linespacing=1.35)
    pdf.savefig(fig, bbox_inches="tight")
    plt.close(fig)


def add_connect_graph(pdf):
    fig, ax = _new_page("连通图（关键函数调用关系）")
    ax.set_xlim(0, 1)
    ax.set_ylim(0, 1)
    ax.axis("off")

    def box(x, y, w, h, label, fc="#E3F2FD", ec="#1565C0"):
        r = mpatches.FancyBboxPatch(
            (x, y),
            w,
            h,
            boxstyle="round,pad=0.02,rounding_size=0.02",
            linewidth=1.0,
            edgecolor=ec,
            facecolor=fc,
        )
        ax.add_patch(r)
        ax.text(x + w / 2, y + h / 2, label, ha="center", va="center", fontsize=9)

    def arrow(x1, y1, x2, y2):
        ax.annotate("", xy=(x2, y2), xytext=(x1, y1), arrowprops=dict(arrowstyle="->", lw=1.0, color="#424242"))

    # nodes
    box(0.05, 0.80, 0.16, 0.08, "run_unified_demo")
    box(0.27, 0.80, 0.16, 0.08, "run_text_pipeline")
    box(0.49, 0.80, 0.16, 0.08, "run_image_lossless_pipeline")

    box(0.27, 0.64, 0.16, 0.08, "extract_text_semantics")
    box(0.27, 0.50, 0.16, 0.08, "encode_text_semantics")
    box(0.27, 0.36, 0.16, 0.08, "text_channel_send_arq")
    box(0.27, 0.22, 0.16, 0.08, "decode_text_semantics")
    box(0.51, 0.22, 0.19, 0.08, "reconstruct_text_from_reference")
    box(0.73, 0.22, 0.20, 0.08, "build_english_sentence_from_keywords")
    box(0.73, 0.36, 0.20, 0.08, "polish_text_via_llm")

    box(0.49, 0.64, 0.16, 0.08, "extract_img_semantics_lossless")
    box(0.49, 0.50, 0.16, 0.08, "encode_img_semantics_packet")
    box(0.49, 0.36, 0.16, 0.08, "backscatter_send_with_fallback")
    box(0.49, 0.22, 0.16, 0.08, "decode_img_semantics_packet")

    box(0.05, 0.08, 0.28, 0.08, "compute_energy_latency_stats")
    box(0.37, 0.08, 0.22, 0.08, "show_text_result_popup")
    box(0.63, 0.08, 0.22, 0.08, "show_tri_objective_result")

    # edges
    arrow(0.21, 0.84, 0.27, 0.84)
    arrow(0.43, 0.84, 0.49, 0.84)

    arrow(0.35, 0.80, 0.35, 0.72)
    arrow(0.35, 0.64, 0.35, 0.58)
    arrow(0.35, 0.50, 0.35, 0.44)
    arrow(0.35, 0.36, 0.35, 0.30)
    arrow(0.43, 0.26, 0.51, 0.26)
    arrow(0.43, 0.24, 0.73, 0.24)
    arrow(0.43, 0.26, 0.73, 0.40)

    arrow(0.57, 0.80, 0.57, 0.72)
    arrow(0.57, 0.64, 0.57, 0.58)
    arrow(0.57, 0.50, 0.57, 0.44)
    arrow(0.57, 0.36, 0.57, 0.30)

    arrow(0.32, 0.22, 0.19, 0.16)
    arrow(0.57, 0.22, 0.19, 0.14)
    arrow(0.35, 0.22, 0.48, 0.16)
    arrow(0.57, 0.22, 0.48, 0.16)
    arrow(0.35, 0.22, 0.74, 0.16)
    arrow(0.57, 0.22, 0.74, 0.16)

    pdf.savefig(fig, bbox_inches="tight")
    plt.close(fig)


def add_function_table(pdf):
    rows = [
        ["函数", "作用"],
        ["run_unified_demo", "统一入口，选择图片或文本流程"],
        ["run_text_pipeline", "文本端到端主流程"],
        ["extract_text_semantics", "文本语义提取总控"],
        ["extract_keywords_via_python", "调用 Python 关键词提取"],
        ["snap_keywords_to_source", "关键词对齐原文词形并修复误码"],
        ["merge_split_decimals_with_source", "修复小数拆分/退化（如 18.6、1.1）"],
        ["encode_text_semantics", "关键词与语义向量打包编码"],
        ["text_channel_policy", "依据重要度设置 p_loss / p_bit / retries"],
        ["text_channel_send_arq", "文本语义包 ARQ 发送"],
        ["text_channel_corrupt_once", "文本语义包误码注入"],
        ["decode_text_semantics", "文本语义解码与恢复总控"],
        ["reconstruct_text_from_reference", "从参考原文抽取命中子句重组（保真优先）"],
        ["build_english_sentence_from_keywords", "无参考原文时的保守重建"],
        ["polish_text_via_llm", "可选保守润色（拼写/语法）"],
        ["token_jaccard_ref_rec", "词集合 Jaccard 相似度"],
        ["text_similarity_charwise", "字符级相似度"],
        ["compute_energy_latency_stats", "计算比特/能耗/时延统计"],
        ["show_text_result_popup", "结果展示窗口"],
        ["show_tri_objective_result", "三目标对比图展示"],
    ]
    fig, ax = _new_page("核心函数作用表（按调用主线）")
    table = ax.table(
        cellText=rows[1:],
        colLabels=rows[0],
        loc="center",
        cellLoc="left",
        colWidths=[0.34, 0.62],
    )
    table.auto_set_font_size(False)
    table.set_fontsize(9)
    table.scale(1.0, 1.55)
    for (i, j), cell in table.get_celld().items():
        if i == 0:
            cell.set_facecolor("#1565C0")
            cell.get_text().set_color("white")
            cell.get_text().set_fontweight("bold")
        else:
            cell.set_facecolor("#FAFAFA" if i % 2 else "#FFFFFF")
    pdf.savefig(fig, bbox_inches="tight")
    plt.close(fig)


def add_notes(pdf):
    fig, ax = _new_page("运行与开关说明")
    text = (
        "默认行为（当前版本）：\n"
        "- 文本恢复优先走“抽取式重组”，目标是减少语义偏差与杜撰。\n"
        "- LLM 仅作可选后编辑（语法和拼写润色）。\n\n"
        "常用环境变量：\n"
        "- OLLAMA_MODEL：本地生成模型名\n"
        "- OLLAMA_EMBED_MODEL：embedding 模型名\n"
        "- SEMANTIC_USE_LLM_EXTRACT：是否启用 LLM 抽词（0/1）\n"
        "- SEMANTIC_USE_LLM_POLISH：是否启用 LLM 后编辑（0/1）\n\n"
        "输出说明：\n"
        "- 语义子句：传输侧保留的语义内容词序列\n"
        "- 恢复文本：接收端语义重建结果\n"
        "- 文本相似度：字符 + 词集合 + embedding 融合得分"
    )
    ax.text(0.05, 0.92, text, va="top", fontsize=11, linespacing=1.55)
    ax.text(0.05, 0.08, f"生成文件：{OUT}", fontsize=9, color="#555")
    pdf.savefig(fig, bbox_inches="tight")
    plt.close(fig)


def main():
    with PdfPages(OUT) as pdf:
        add_overview(pdf)
        add_flow(pdf)
        add_tree_view(pdf)
        add_connect_graph(pdf)
        add_function_table(pdf)
        add_notes(pdf)
    print(f"已生成: {OUT}")


if __name__ == "__main__":
    main()

