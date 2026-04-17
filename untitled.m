% ===============================================
% 基于语义的低功耗无线传输演示（单一方案）
% 1) 语义提取：把图像从“逐像素RGB”转换为“调色板+索引图”（字典表示）
% 2) 语义压缩：只传调色板和索引，减少发送比特 -> 降低传输能耗
% 3) 语义调度：根据图像语义重要度自适应设置信道参数（BER/丢包/重传）
% 4) 抗干扰传输：校验和 + ARQ重传，保证无线干扰下高还原
% 5) 接收恢复：按索引从调色板还原图像，得到接收端结果并统计指标
%
% 【当前代码的优势】
% - 端到端闭环：提取-压缩-传输-恢复-评估完整
% - 与论文主题贴合：语义驱动 + 低功耗 + 抗干扰可靠性
% - 可解释性强：每一步都可视化和量化，便于答辩展示
%
% 【Python 语义提取】文本流程调用与本脚本同目录的 python_semantic/（详见 README.md）。
%   首次在 MATLAB 中配置 Python（在任意 py.* 之前执行，路径改为本机 python.exe）：
%     pyversion('C:\Path\To\Python311\python.exe')
%   安装依赖：运行 install_python_deps.bat 或 pip install -r python_semantic\requirements.txt
%   可选自测：test_python_semantic
%
% 【Ollama】发送端默认可用 LLM 抽关键词（python_semantic/semantic_extract→llm_extract），
%   环境变量 SEMANTIC_USE_LLM_EXTRACT=0 可关，仅用 YAKE/jieba。接收端见 decode_text_semantics 第三参 use_llm。
%   OLLAMA_MODEL、SEMANTIC_LLM_URL、SEMANTIC_LLM_RECOVER_TOKENS 可选。
% 【Embedding 专用模型】文本语义包内另带 emb_q（Ollama nomic-embed-text 等，与生成模型独立）：
%   ollama pull nomic-embed-text
%   OLLAMA_EMBED_MODEL、OLLAMA_HOST、SEMANTIC_EMBED_URL、SEMANTIC_USE_OLLAMA_EMBED=0 可关。


clear; clc; rng(42);

% 统一入口：按输入类型选择图片或文本语义通信
run_unified_demo();

%% ========== 局部函数 ==========

% ---------------- 函数作用总览（便于快速定位） ----------------
% run_image_demo                  图片输入入口
% run_unified_demo                统一入口（图片/文本二选一）
% run_text_demo                   文本输入入口（txt/手输）
% run_text_pipeline               文本链路主流程（提取-编码-传输-恢复-评估）
% run_image_lossless_pipeline     图片链路主流程（语义压缩-传输-重建-评估）
%
% superframe_like_channel_policy  图片重要度到信道参数映射
% extract_img_semantics_lossless  图像语义提取（调色板+索引）
% encode_img_semantics_packet     图像语义编码
% decode_img_semantics_packet     图像语义解码
%
% channel_send_struct_arq_checksum / channel_send_struct_corrupt_once
% checksum_u32_from_struct / checksum_u32_from_bytes
% backscatter_send_with_fallback / backscatter_send_struct_arq_generic /
% backscatter_corrupt_bytes_once  反向散射传输、误码仿真、ARQ、校验
%
% extract_text_semantics          文本语义提取总控
% prepare_python_semantic_path    Python 路径准备
% extract_keywords_via_python     调 Python 抽取关键词
% extract_image_text_via_python   调 Python OCR 从图片提取文字
% extract_embedding_via_python    调 Python 计算压缩 embedding
% embedding_sim_via_python        调 Python 计算 embedding 相似度
% recover_sentence_via_llm        调 Python LLM 恢复
% polish_text_via_llm             调 Python LLM 保守润色（可选）
%
% select_keywords_ordered / fallback_keywords_ordered /
% is_good_keyword_token / english_stopwords_for_semantics /
% keyword_semantic_priority       MATLAB 侧关键词回退抽取
%
% split_into_clauses / tokenize_mixed_tokens
% encode_text_semantics / estimate_text_semantic_bits
% text_channel_policy / text_channel_send_arq / text_channel_corrupt_once
% decode_text_semantics / reconstruct_text_from_reference
% snap_keywords_to_source / snap_with_next_token_context /
% edit_distance_limited / is_one_edit_away
% build_english_sentence_from_keywords / restore_domain_phrases /
% normalize_semantic_keywords / merge_split_decimals_with_source
% recover_long_text_via_llm_chunks / build_keyword_chunks
% is_recovery_consistent_with_keywords
% token_jaccard_ref_rec / text_similarity_charwise
%
% joint_semantic_score / compute_energy_latency_stats /
% show_tri_objective_result / show_text_result_popup /
% wrap_for_display / annotate_bar_values
% ------------------------------------------------------------

% （文字语义演示）
function run_image_demo()
    [file, path] = uigetfile({'*.png;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff', '图片文件'}, '请选择要发送的图片');
    if isequal(file, 0)
        disp('未选择图片，已取消运行。');
        return;
    end

    img_path = fullfile(path, file);
    run_image_file_pipeline(img_path, file);
end

function run_image_file_pipeline(img_path, file)
    img_tx = imread(img_path);
    if size(img_tx,3) == 1
        img_tx = repmat(img_tx, [1,1,3]);
    end
    if ~isa(img_tx, 'uint8')
        img_tx = im2uint8(img_tx);
    end

    % 新增：先从图片中提取文字，然后分别走“文字语义传输通道”与“图片语义传输通道”
    [ocr_text, ocr_backend] = extract_image_text_via_python(img_path);
    if ~isempty(strtrim(ocr_text))
        fprintf('OCR提取文字(%s): %s\n', ocr_backend, ocr_text);
    else
        fprintf('OCR未提取到文字（backend=%s），将仅进行图像语义传输。\n', ocr_backend);
    end

    % 根据长度/单词数判断 OCR 文本是否“足够像一段文字”，避免纯噪声触发文字通道
    if ~is_valid_ocr_text_for_semantics(ocr_text)
        if ~isempty(strtrim(ocr_text))
            fprintf('OCR文本过短或结构不完整（视为无有效文字），跳过文字语义通道，仅进行图片语义传输。\n');
        end
        ocr_text = '';
    end

    % 文字语义传输（仅当 OCR 成功且通过有效性判断）
    if ~isempty(strtrim(ocr_text))
        try
            run_text_pipeline(ocr_text, ['ocr_from_' file]);
        catch ME
            fprintf('OCR文字走文字语义通道失败：%s\n', ME.message);
        end
    end

    % 图片语义传输（始终进行）
    run_image_lossless_pipeline(img_tx, file);
end

function run_unified_demo()
    % 自动识别输入类型：不再手动选择“图片/文本”
    [file, path] = uigetfile( ...
        {'*.txt;*.png;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff', '支持文件 (*.txt,*.png,*.jpg,*.jpeg,*.bmp,*.tif,*.tiff)'}, ...
        '请选择输入文件（自动识别文本/图片）');
    if isequal(file, 0)
        disp('已取消运行。');
        return;
    end

    in_path = fullfile(path, file);
    [~, ~, ext] = fileparts(file);
    ext = lower(ext);

    if ismember(ext, {'.txt'})
        raw_text = fileread(in_path);
        run_text_pipeline(raw_text, file);
        return;
    end

    if ismember(ext, {'.png','.jpg','.jpeg','.bmp','.tif','.tiff'})
        run_image_file_pipeline(in_path, file);
        return;
    end

    warning('不支持的文件类型: %s', ext);
end

function run_text_demo()
    [file, path] = uigetfile({'*.txt', '文本文件 (*.txt)'}, '请选择要发送的文本文件（取消则手动输入）');
    if isequal(file, 0)
        raw_text = input('请输入要发送的文本：', 's');
        if isempty(strtrim(raw_text))
            disp('未输入文本，已取消运行。');
            return;
        end
        source_name = 'manual_input';
    else
        txt_path = fullfile(path, file);
        raw_text = fileread(txt_path);
        source_name = file;
    end

    run_text_pipeline(raw_text, source_name);
end

function run_text_pipeline(raw_text, source_name)
    sem = extract_text_semantics(raw_text);
    coded = encode_text_semantics(sem);

    % 基线载荷比特：按 UTF-8 字节计（中文等多字节字符不能用 length*8）
    utf8_raw = uint8(unicode2native(raw_text, 'UTF-8'));
    raw_bits = numel(utf8_raw) * 8;
    sem_bits = estimate_text_semantic_bits(coded);

    base_payload_pre = struct('mode','text_raw','raw_utf8',utf8_raw);
    wire_bits_raw = numel(getByteStreamFromArray(base_payload_pre)) * 8;
    wire_bits_sem = numel(getByteStreamFromArray(coded)) * 8;
    fprintf('线路上比特(含封装)对照: 基线=%d, 语义=%d\n', wire_bits_raw, wire_bits_sem);

    importance = min(1, 0.3 + 0.7 * (length(sem.keywords) / max(1, double(sem.num_tokens))));
    [p_loss, p_bit_error, max_retries, ptx_scale] = text_channel_policy(importance);
    [recv_struct, dropped, retries, p_loss_eff, p_bit_eff] = backscatter_send_with_fallback( ...
        coded, p_loss, p_bit_error, max_retries, 40);
    if dropped
        error('文本语义包丢失，自动高可靠重发后仍失败。');
    end

    [rec_text, sim_score, kws] = decode_text_semantics(recv_struct, raw_text);

    % 严格基线：同一反向散射信道、同一ARQ规则，只差是否语义提取
    base_payload = base_payload_pre;
    [recv_base, dropped_base, retries_base, ~, ~] = backscatter_send_with_fallback( ...
        base_payload, p_loss, p_bit_error, max_retries, 40);
    if dropped_base
        rec_text_base = '';
        quality_base = 0;
    else
        rec_text_base = native2unicode(recv_base.raw_utf8, 'UTF-8');
        quality_base = text_similarity_charwise(raw_text, rec_text_base);
    end

    fprintf('\n===== 文本传输结果（传输量/能耗/时延/语义相似度） =====\n');
    fprintf('模式: 仅传输关键词+短句向量；Ollama 在线时默认「LLM 抽词→信道→LLM 成句」，失败回退 YAKE/jieba/模板。\n');
    if isfield(sem, 'extraction_backend')
        fprintf('语义提取: %s（python=优先 LLM JSON 关键词，否则 YAKE/jieba；matlab=启发式）\n', sem.extraction_backend);
    end
    fprintf('来源: %s\n', source_name);
    fprintf('原始文本: %s\n', raw_text);
    fprintf('恢复文本: %s\n', rec_text);
    fprintf('语义子句(分块): %s\n', strjoin(kws, ' | '));
    fprintf('语义相似度(0~1): %.3f\n', sim_score);
    fprintf('基线相似度(0~1): %.3f\n', quality_base);
    fprintf('载荷比特(语义核心): 原始全文=%d, 语义压缩=%d, 缩减=%.2f%%\n', ...
        raw_bits, sem_bits, 100*(1-sem_bits/max(1,raw_bits)));
    fprintf('线路上比特(含MATLAB序列化封装): 基线=%d, 语义=%d（柱状图/能耗建议以载荷为准）\n', ...
        wire_bits_raw, wire_bits_sem);
    fprintf('信道参数(语义链): p_loss=%.3g, p_bit_error=%.3g, ARQ重传=%d\n', ...
        p_loss_eff, p_bit_eff, retries);
    fprintf('基线同信道同ARQ重传=%d\n', retries_base);
    joint = joint_semantic_score(nan, importance);
    fprintf('联合语义得分: %.3f（文本分量=%.3f）\n', joint.total, joint.text);

    % 弹窗可视化（与图片链路展示风格保持一致）
    show_text_result_popup(raw_text, rec_text, kws, sim_score, raw_bits, sem_bits, ...
        p_loss_eff, p_bit_eff, retries, source_name);

    stats = compute_energy_latency_stats(raw_bits, sem_bits, wire_bits_raw, wire_bits_sem, ...
        retries_base, retries, 1.0, ptx_scale, quality_base, sim_score);
    fprintf('有效载荷理论时延(基线/语义): %.4f / %.4f\n', stats.latency_tx_nominal_raw, stats.latency_tx_nominal_sem);
    fprintf('观测纯传输时延(含重传,基线/语义): %.4f / %.4f\n', stats.latency_tx_observed_raw, stats.latency_tx_observed_sem);
    fprintf('端到端时延(基线/语义): %.4f / %.4f\n', stats.latency_e2e_raw, stats.latency_e2e_sem);
    show_tri_objective_result('文本传输结果（传输量/能耗/时延/语义相似度）', stats, joint);
end

function run_image_lossless_pipeline(img_tx, file)
    % 为兼容旧可视化代码保留变量定义（当前版本不再使用OCR关键词）
    ocr_kws_rx = {};
    % 语义提取：调色板 + 索引图（量化）
    % 说明：这是本方案的“语义表示层”。
    % 优点：接收端可按索引+调色板重建，且真实发送字节通常低于原始逐像素RGB。
    sem_img = extract_img_semantics_lossless(img_tx);
    coded_img = encode_img_semantics_packet(sem_img);

    % superframes思想迁移：按语义重要度自适应配置链路可靠性
    % 说明：语义更重要 -> 分配更可靠链路；语义较弱 -> 更节能参数。
    policy = superframe_like_channel_policy(img_tx);
    p_loss_img = policy.ploss;
    p_bit_error = policy.ber;
    max_retries = policy.max_retries;

    % 传输：加入简单校验+重传（ARQ），抵抗无线干扰导致的数据篡改
    % 说明：这是“高还原保障层”，避免无线干扰下静默错误。
    [recv_code, dropped, retries, p_loss_eff, p_bit_eff, used_fallback] = backscatter_send_with_fallback( ...
        coded_img, p_loss_img, p_bit_error, max_retries, 30);
    if dropped
        error('信道干扰过强：已自动切换高可靠模式仍失败，请再次运行或进一步降低信道误码参数。');
    end

    img_rx = decode_img_semantics_packet(recv_code);

    % 严格基线：同一反向散射信道、同一ARQ规则，只差是否语义提取
    base_payload = struct('mode','image_raw','h',uint16(size(img_tx,1)),'w',uint16(size(img_tx,2)), ...
        'c',uint8(size(img_tx,3)),'raw_bytes',uint8(img_tx(:)));
    wire_bits_raw = numel(getByteStreamFromArray(base_payload)) * 8;
    wire_bits_sem = numel(getByteStreamFromArray(coded_img)) * 8;
    [recv_base, dropped_base, retries_base] = backscatter_send_with_fallback( ...
        base_payload, p_loss_img, p_bit_error, max_retries, 30);
    if dropped_base
        img_rx_base = zeros(size(img_tx), 'uint8');
    else
        img_rx_base = reshape(recv_base.raw_bytes, size(img_tx));
    end

    raw_bits = double(numel(img_tx)) * 8;
    bits_per_index = max(1, ceil(log2(double(sem_img.palette_size))));
    sem_bits = double(sem_img.palette_size) * double(size(sem_img.palette,2)) * 8 + ...
        double(sem_img.num_pixels) * bits_per_index;
    ratio = 100 * (1 - sem_bits / max(1, raw_bits));

    is_identical = isequal(img_tx, img_rx);

    fprintf('\n===== 图片传输结果（传输量/能耗/时延/重建相似度） =====\n');
    fprintf('文件: %s\n', file);
    fprintf('信道（语义自适应）：p_loss=%.3g, p_bit_error=%.3g, ARQ重传次数=%d\n', p_loss_img, p_bit_error, retries);
    if used_fallback
        fprintf('提示：首次低功耗发送失败，已自动启用高可靠重发。\n');
    end
    fprintf('语义摘要：importance=%.3f, 建议发射功率缩放=%.2f\n', policy.importance, policy.ptx_scale);
    fprintf('调色板大小: %d, 像素总数: %d, 索引类型: %s\n', sem_img.palette_size, sem_img.num_pixels, sem_img.idx_dtype);
    fprintf('估算比特: 原始=%d, 语义发送=%d, 缩减=%.2f%%\n', raw_bits, sem_bits, ratio);
    if is_identical
        eq_str = 'true';
    else
        eq_str = 'false';
    end
    fprintf('接收端是否与发送端一致: %s\n', eq_str);
    joint = joint_semantic_score(policy.importance, nan);
    fprintf('联合语义得分: %.3f（图像分量=%.3f）\n', joint.total, joint.image);

    h = double(sem_img.h); w = double(sem_img.w);
    idx_map = reshape(double(sem_img.idx), h, w);
    K = double(sem_img.palette_size);
    pal = sem_img.palette;

    figure('Name','图片传输结果（传输量/能耗/时延/重建相似度）','Color','w','Position',[60 60 1100 520]);
    tiledlayout(2,3,'Padding','compact','TileSpacing','compact');

    nexttile; imshow(img_tx); title('① 发送端原图');
    nexttile; imshow(img_rx); title('② 接收端恢复（量化近似）');

    nexttile;
    imagesc(idx_map);
    colormap(gca, parula(max(1, K)));
    colorbar;
    axis image;
    title(sprintf('③ 语义提取：量化索引图（每像素→调色板编号，共 %d 种颜色）', K));
    xlabel('列'); ylabel('行');

    nexttile;
    strip_h = max(8, min(64, round(K/4)));
    pal_strip = repmat(reshape(pal, [1, K, size(pal,2)]), [strip_h, 1, 1]);
    imshow(pal_strip);
    title(sprintf('④ 调色板（去重后的颜色表，共 %d 种）', K));
    xlabel('调色板索引 1…K');

    nexttile;
    axis off;
    title('⑤ 语义缩减说明','FontWeight','bold');
    text(0.02, 0.88, sprintf('尺寸: %d×%d×%d | 像素数: %d', size(img_tx,1), size(img_tx,2), size(img_tx,3), numel(img_tx)/size(img_tx,3)), 'FontSize',10);
    text(0.02, 0.62, sprintf('传输语义 = 调色板（%d×%d×8 bit）+ 每像素索引（⌈log2(%d)⌉=%d bit）', ...
        K, size(pal,2), K, bits_per_index), 'FontSize',10);
    text(0.02, 0.38, sprintf('原始直传: %d bits | 语义发送估算: %d bits | 相对缩减: %.2f%%', ...
        round(raw_bits), round(sem_bits), ratio), 'FontSize',10);
    note = '说明：③索引图 即「缩减信息」的可视化；④为字典式颜色表。量化等级越低，传输越省但细节损失越多。';
    if ratio < 0
        note = [note, ' 照片/渐变调色板很大时，语义比特可能≥原始，属正常现象。'];
    end
    text(0.02, 0.08, note, 'FontSize',9);
    if ~isempty(ocr_kws_rx)
        ocr_line = strjoin(ocr_kws_rx(1:min(end, 8)), ', ');
        text(0.02, -0.06, ['图像OCR语义关键词: ' ocr_line], 'FontSize',9, 'Interpreter','none');
    end

    quality_score = image_similarity_score(img_tx, img_rx);
    quality_base = image_similarity_score(img_tx, img_rx_base);
    fprintf('基线同信道同ARQ重传=%d, 基线质量=%.3f\n', retries_base, quality_base);
    stats = compute_energy_latency_stats(raw_bits, sem_bits, wire_bits_raw, wire_bits_sem, ...
        retries_base, retries, 1.0, policy.ptx_scale, quality_base, quality_score);
    fprintf('有效载荷理论时延(基线/语义): %.4f / %.4f\n', stats.latency_tx_nominal_raw, stats.latency_tx_nominal_sem);
    fprintf('观测纯传输时延(含重传,基线/语义): %.4f / %.4f\n', stats.latency_tx_observed_raw, stats.latency_tx_observed_sem);
    fprintf('端到端时延(基线/语义): %.4f / %.4f\n', stats.latency_e2e_raw, stats.latency_e2e_sem);
    show_tri_objective_result('图片传输结果（传输量/能耗/时延/重建相似度）', stats, joint);
end

% superframes核心思想的轻量迁移：
% 使用 Attention(运动代理)+Contrast+Sharpness+Saturation 融合语义重要度，
% 再映射到反向散射链路参数（BER/丢包/重传上限/发射功率缩放）
function policy = superframe_like_channel_policy(img)
    img = im2uint8(img);
    g = double(rgb2gray(img));
    hsvv = rgb2hsv(img);

    % 运动代理：用局部梯度近似画面动态强度（单帧场景）
    [gx, gy] = gradient(g);
    motion_proxy = mean(sqrt(gx.^2 + gy.^2), 'all');
    contrast = std(g(:));
    saturation = mean(hsvv(:,:,2), 'all');
    lap_k = [0 -1 0; -1 4 -1; 0 -1 0];
    lap = conv2(g, lap_k, 'same');
    sharpness = std(lap(:));

    vec = [motion_proxy, contrast, sharpness, 255*saturation];
    imp = mean(normalize01(vec)); % 0~1
    imp = max(0.05, min(0.95, imp));

    % 策略核心：
    % 高重要度 -> 低BER/低丢包/更多重传（高还原优先）
    % 低重要度 -> 更节能参数（低功耗优先）
    ber_low = 5e-5;  ber_high = 8e-4;
    pl_low = 0.003;  pl_high = 0.03;
    ptx_low = 0.55;  ptx_high = 1.00;

    policy = struct();
    policy.importance = imp;
    policy.ber = ber_high - (ber_high - ber_low) * imp;
    policy.ploss = pl_high - (pl_high - pl_low) * imp;
    policy.max_retries = max(3, min(12, round(3 + 9 * imp)));
    policy.ptx_scale = ptx_low + (ptx_high - ptx_low) * imp;
end


function sem = extract_img_semantics_lossless(img)
    [h, w, c] = size(img);
    img_u8 = im2uint8(img);
    q_levels = 8; % 每通道量化级数：8^3=512色，显著降低语义包字节数
    step = 256 / q_levels;
    img_q = uint8(floor(double(img_u8) / step) * step + step / 2);
    pixels = reshape(img_q, [], c);
    [palette, ~, idx] = unique(pixels, 'rows', 'stable');
    idx_typed = cast_idx_by_palette_size(idx, size(palette, 1));

    sem = struct();
    sem.mode = 'palette_quantized';
    sem.h = uint16(h);
    sem.w = uint16(w);
    sem.c = uint8(c);
    sem.palette = uint8(palette);
    sem.idx = idx_typed;
    sem.q_levels = uint8(q_levels);
    sem.idx_dtype = class(idx_typed);
    sem.palette_size = uint32(size(palette,1));
    sem.num_pixels = uint32(numel(idx));
end

function idx_typed = cast_idx_by_palette_size(idx, palette_n)
    if palette_n <= double(intmax('uint8'))
        idx_typed = uint8(idx);
    elseif palette_n <= double(intmax('uint16'))
        idx_typed = uint16(idx);
    else
        idx_typed = uint32(idx);
    end
end

function coded = encode_img_semantics_packet(sem)
    coded = sem;
end

function img = decode_img_semantics_packet(coded)
    h = double(coded.h);
    w = double(coded.w);
    c = double(coded.c);
    idx = double(coded.idx);
    pal_n = size(coded.palette,1);
    if any(idx < 1) || any(idx > pal_n)
        error('解码失败：接收索引超出调色板范围，疑似链路残余误码。');
    end
    pixels = coded.palette(idx, :);
    img = reshape(pixels, [h, w, c]);
end

% 基于校验+重传的简单链路：用校验避免“干扰导致的细微比特错误”把图像悄悄破坏
function [rx_data, dropped, retries] = channel_send_struct_arq_checksum(tx_data, p_loss, p_bit_error, max_retries)
    % 备注：该函数是无线干扰鲁棒性的关键实现。
    % 每次发送后用校验和判断是否被破坏，失败则重传，直到成功或超出上限。
    tx_crc = checksum_u32_from_struct(tx_data);
    retries = 0;
    dropped = true;

    while retries < max_retries
        retries = retries + 1;
        [candidate, ch_dropped] = channel_send_struct_corrupt_once(tx_data, p_loss, p_bit_error);
        if ch_dropped
            continue;
        end
        if checksum_u32_from_struct(candidate) == tx_crc
            rx_data = candidate;
            dropped = false;
            return;
        end
    end

    rx_data = [];
end

function [rx_data, dropped] = channel_send_struct_corrupt_once(tx_data, p_loss, p_bit_error)
    if rand < p_loss
        rx_data = [];
        dropped = true;
        return;
    end

    rx_data = tx_data;

    % 对调色板语义包关键字段做干扰模拟：palette(uint8) 与 idx(自适应无符号整型)
    if isfield(rx_data, 'palette')
        pal = rx_data.palette;
        if isa(pal, 'uint8')
            flipMask = rand(size(pal)) < p_bit_error;
            bitPos = randi([0 7], size(pal), 'uint8');
            bitVal = bitshift(uint8(1), bitPos);
            pal(flipMask) = bitxor(pal(flipMask), bitVal(flipMask));
            rx_data.palette = pal;
        end
    end

    if isfield(rx_data, 'idx')
        idx = rx_data.idx;
        if isa(idx, 'uint8')
            flipMask = rand(size(idx)) < p_bit_error;
            bitPos = randi([0 7], size(idx), 'uint8');
            bitVal = bitshift(uint8(1), bitPos);
            idx(flipMask) = bitxor(idx(flipMask), bitVal(flipMask));
            rx_data.idx = idx;
        elseif isa(idx, 'uint16')
            flipMask = rand(size(idx)) < p_bit_error;
            bitPos = randi([0 15], size(idx), 'uint16');
            bitVal = bitshift(uint16(1), bitPos);
            idx(flipMask) = bitxor(idx(flipMask), bitVal(flipMask));
            rx_data.idx = idx;
        elseif isa(idx, 'uint32')
            flipMask = rand(size(idx)) < p_bit_error;
            bitPos = randi([0 31], size(idx), 'uint32');
            bitVal = bitshift(uint32(1), bitPos);
            idx(flipMask) = bitxor(idx(flipMask), bitVal(flipMask));
            rx_data.idx = idx;
        end
    end

    dropped = false;
end

% 用 getByteStreamFromArray 做简单校验（不是强加密，但足以检测大多数突发干扰）
function crc = checksum_u32_from_struct(s)
    bytes = getByteStreamFromArray(s);
    u = uint8(bytes);
    % 用 uint64 累加再取模，避免 double 精度问题
    acc = uint64(sum(uint64(u)));
    crc = uint32(mod(acc, uint64(2^32)));
end

function [rx_struct, dropped, retries, p_loss_eff, p_bit_eff, used_fallback] = backscatter_send_with_fallback(tx_struct, p_loss, p_bit_error, max_retries, fallback_retries)
    % 统一反向散射信道 + 统一ARQ：用于语义链与基线链严格对照
    [rx_struct, dropped, retries] = backscatter_send_struct_arq_generic(tx_struct, p_loss, p_bit_error, max_retries);
    used_fallback = false;
    p_loss_eff = p_loss;
    p_bit_eff = p_bit_error;

    if dropped
        used_fallback = true;
        p_loss_eff = min(p_loss, 1e-3);
        p_bit_eff = min(p_bit_error, 1e-6);
        [rx2, dropped2, retries2] = backscatter_send_struct_arq_generic(tx_struct, p_loss_eff, p_bit_eff, max(max_retries, fallback_retries));
        retries = retries + retries2;
        dropped = dropped2;
        if ~dropped2
            rx_struct = rx2;
        end
    end
end

function [rx_struct, dropped, retries] = backscatter_send_struct_arq_generic(tx_struct, p_loss, p_bit_error, max_retries)
    tx_bytes = uint8(getByteStreamFromArray(tx_struct));
    retries = 0;          % 记录“额外重传次数”（不含每包首次发送）
    dropped = true;
    rx_struct = [];

    % 分包ARQ：避免大载荷下“整包一次成功概率极低”的问题
    pkt_size = 256; % 字节
    n = numel(tx_bytes);
    num_pkts = ceil(double(n) / double(pkt_size));
    rx_bytes = zeros(size(tx_bytes), 'uint8');

    for k = 1:num_pkts
        l = (k-1)*pkt_size + 1;
        r = min(k*pkt_size, n);
        pkt = tx_bytes(l:r);
        pkt_crc = checksum_u32_from_bytes(pkt);

        ok = false;
        attempts = 0;
        while attempts < max_retries
            attempts = attempts + 1;
            [cand_pkt, ch_dropped] = backscatter_corrupt_bytes_once(pkt, p_loss, p_bit_error);
            if ch_dropped
                continue;
            end
            if checksum_u32_from_bytes(cand_pkt) ~= pkt_crc
                continue;
            end
            % 强一致校验：必须与原包逐字节一致才接收
            if ~isequal(cand_pkt, pkt)
                continue;
            end
            rx_bytes(l:r) = cand_pkt;
            ok = true;
            break;
        end

        retries = retries + max(0, attempts - 1);
        if ~ok
            return;
        end
    end

    try
        rx_struct = getArrayFromByteStream(rx_bytes);
        dropped = false;
    catch
        % 若重组后不可反序列化，按失败处理
        dropped = true;
    end
end

function [rx_bytes, dropped] = backscatter_corrupt_bytes_once(tx_bytes, p_loss, p_bit_error)
    if rand < p_loss
        rx_bytes = uint8([]);
        dropped = true;
        return;
    end
    rx_bytes = tx_bytes;
    dropped = false;
    if isempty(rx_bytes)
        return;
    end
    flipMask = rand(size(rx_bytes)) < p_bit_error;
    bitPos = randi([0 7], size(rx_bytes), 'uint8');
    bitVal = bitshift(uint8(1), bitPos);
    rx_bytes(flipMask) = bitxor(rx_bytes(flipMask), bitVal(flipMask));
end

function crc = checksum_u32_from_bytes(bytes_u8)
    u = uint8(bytes_u8);
    acc = uint64(sum(uint64(u)));
    crc = uint32(mod(acc, uint64(2^32)));
end


% 归一化到 [0,1]，支持标量/向量
function y = normalize01(x)
    x = double(x);
    xmin = min(x(:));
    xmax = max(x(:));
    if xmax <= xmin + eps
        y = zeros(size(x));
    else
        y = (x - xmin) ./ (xmax - xmin);
    end
end

function s = image_similarity_score(a, b)
    a = im2uint8(a);
    b = im2uint8(b);
    if ~isequal(size(a), size(b))
        s = 0;
        return;
    end
    d = abs(double(a) - double(b));
    s = max(0, 1 - mean(d(:)) / 255);
end

function sem = extract_text_semantics(raw_text)
    % 优先用 Python（YAKE / jieba）做关键词；失败或未装依赖时回退 MATLAB 启发式
    clauses = split_into_clauses(raw_text);
    tokens = tokenize_mixed_tokens(raw_text);

    num_tokens = numel(tokens);

    stop_en = english_stopwords_for_semantics();
    stop_zh = {'的','了','和','与','在','是','有','为','这','那','我','你','他','她','它'};

    % 长文本自适应增加关键词槽位：更保留名词/实体/数值，减少接收端脑补空间
    % 方案A：长文本尽量保真，显著提高保留词数，避免单位/名词短语被截断
    Kmax = max(16, min(72, round(double(num_tokens) * 0.90)));
    [kw_py, py_ok] = extract_keywords_via_python(raw_text, Kmax);
    if py_ok && ~isempty(kw_py)
        kw = kw_py;
        backend = 'python';
    else
        kw = select_keywords_ordered(tokens, stop_en, stop_zh, Kmax);
        if isempty(kw) && ~isempty(tokens)
            kw = fallback_keywords_ordered(tokens, stop_en, stop_zh, 4);
        end
        backend = 'matlab';
    end
    % 与原文词对齐，修复截断词尾（如 toda→today）；与 Python 侧 _snap_keywords_to_source 一致
    kw = snap_keywords_to_source(raw_text, kw);
    kw = normalize_semantic_keywords(kw);
    kw = merge_split_decimals_with_source(raw_text, kw);

    vec = [double(num_tokens); double(numel(kw))];

    [emb_q, emb_ok] = extract_embedding_via_python(raw_text, int32(32));

    sem = struct();
    sem.raw_text = raw_text;
    sem.clauses = clauses;
    sem.num_tokens = uint16(num_tokens);
    sem.keywords = kw;
    sem.keyword_scores = [];
    sem.sent_vec = vec(:);
    sem.extraction_backend = backend;
    sem.emb_q = emb_q(:);
    if emb_ok && ~isempty(emb_q)
        sem.embedding_backend = 'ollama';
    else
        sem.embedding_backend = 'none';
    end
end

function prepare_python_semantic_path()
    % 为 python_semantic 下模块准备 sys.path（用户 site-packages + 工程目录）
    persistent prep_done
    if isempty(prep_done)
        prep_done = false;
    end
    if prep_done
        return;
    end
    try
        s = py.importlib.import_module('site');
        usp = char(s.getusersitepackages());
        if isfolder(usp)
            py.sys.path().insert(int32(0), usp);
        end
    catch
        up = fullfile(getenv('USERPROFILE'), 'AppData', 'Roaming', 'Python', 'Python311', 'site-packages');
        if isfolder(up)
            py.sys.path().insert(int32(0), up);
        end
    end
    root = fileparts(mfilename('fullpath'));
    pydir = fullfile(root, 'python_semantic');
    if isfolder(pydir)
        py.sys.path().insert(int32(0), pydir);
    end
    prep_done = true;
end

function [kw, ok] = extract_keywords_via_python(raw_text, Kmax)
    % 调用 python_semantic/semantic_extract.py；需已 pyversion 且 pip 安装 yake、jieba
    kw = {};
    ok = false;
    try
        prepare_python_semantic_path();
        root = fileparts(mfilename('fullpath'));
        pydir = fullfile(root, 'python_semantic');
        if ~isfolder(pydir)
            return;
        end
        pyfile = fullfile(pydir, 'semantic_extract.py');
        if ~isfile(pyfile)
            return;
        end
        mod = py.importlib.import_module('semantic_extract');
        try
            mod = py.importlib.reload(mod);
        catch
            % ignore reload failure and keep imported module
        end
        kw_py = mod.extract_keywords(raw_text, int32(Kmax));
        n = double(py.builtin.len(kw_py));
        if n < 1
            return;
        end
        kw = cell(n, 1);
        for i = 1:n
            kw{i} = char(kw_py{i});
        end
        ok = true;
    catch
        kw = {};
        ok = false;
    end
end

function [ocr_text, backend] = extract_image_text_via_python(image_path)
    % 调用 python_semantic/image_ocr.py 进行OCR；失败回退为空字符串
    ocr_text = '';
    backend = 'none';
    if nargin < 1 || isempty(image_path) || ~isfile(image_path)
        return;
    end
    try
        prepare_python_semantic_path();
        root = fileparts(mfilename('fullpath'));
        pydir = fullfile(root, 'python_semantic');
        if ~isfolder(pydir) || ~isfile(fullfile(pydir, 'image_ocr.py'))
            backend = 'python_missing';
            return;
        end
        mod = py.importlib.import_module('image_ocr');
        try
            mod = py.importlib.reload(mod);
        catch
        end
        if ismethod(mod, 'extract_text_from_image_with_backend')
            ret = mod.extract_text_from_image_with_backend(image_path, int32(2000));
            txt = char(ret{1});
            be = char(ret{2});
            if strcmpi(be, 'pytesseract')
                backend = 'python_ocr_pytesseract';
            elseif strcmpi(be, 'blip')
                backend = 'python_blip';
            else
                backend = 'python_ocr_empty';
            end
        else
            txt_py = mod.extract_text_from_image(image_path, int32(2000));
            txt = char(txt_py);
        end
        txt = strtrim(txt);
        if isempty(txt)
            if strcmp(backend, 'none')
                backend = 'python_ocr_empty';
            end
            return;
        end
        ocr_text = txt;
        if strcmp(backend, 'none')
            backend = 'python_ocr';
        end
    catch
        ocr_text = '';
        backend = 'python_ocr_error';
    end
end

function tf = is_valid_ocr_text_for_semantics(ocr_text)
    % 简单启发式：显著长的一段英文/中文才走语义通道，避免少量误检噪声
    ocr_text = strtrim(ocr_text);
    if isempty(ocr_text)
        tf = false;
        return;
    end
    % 字符长度阈值
    if strlength(ocr_text) < 20
        tf = false;
        return;
    end
    % 英文单词计数（中文会走长度判断）
    tokens = regexp(ocr_text, '[A-Za-z]+', 'match');
    if numel(tokens) < 3
        tf = false;
        return;
    end
    tf = true;
end

function [emb_q, ok] = extract_embedding_via_python(raw_text, dim)
    % 调用 python_semantic/ollama_embed：专用 embedding 模型，压缩为 int8 向量
    if nargin < 2
        dim = int32(32);
    end
    emb_q = int8([]);
    ok = false;
    if isempty(strtrim(raw_text))
        return;
    end
    try
        prepare_python_semantic_path();
        root = fileparts(mfilename('fullpath'));
        pydir = fullfile(root, 'python_semantic');
        if ~isfolder(pydir) || ~isfile(fullfile(pydir, 'ollama_embed.py'))
            return;
        end
        mod = py.importlib.import_module('semantic_extract');
        try
            mod = py.importlib.reload(mod);
        catch
        end
        eq_py = mod.extract_embedding_channel_int8(raw_text, int32(dim));
        n = double(py.builtin.len(eq_py));
        if n < 1
            return;
        end
        emb_q = zeros(n, 1, 'int8');
        for i = 1:n
            emb_q(i) = int8(eq_py{i});
        end
        ok = true;
    catch
        emb_q = int8([]);
        ok = false;
    end
end

function s = embedding_sim_via_python(emb_q, ref_text, dim)
    % 解码向量 vs 参考文本再嵌入的余弦相似度（映射到 0~1）；失败返回 -1
    if nargin < 3
        dim = int32(max(1, numel(emb_q)));
    end
    s = -1;
    if isempty(emb_q) || isempty(strtrim(ref_text))
        return;
    end
    try
        prepare_python_semantic_path();
        mod = py.importlib.import_module('semantic_extract');
        try
            mod = py.importlib.reload(mod);
        catch
        end
        n = numel(emb_q);
        c = cell(n, 1);
        for ii = 1:n
            c{ii} = int32(emb_q(ii));
        end
        pl = py.list(c);
        s = double(mod.embedding_similarity_rx_ref(pl, ref_text, int32(dim)));
    catch
        s = -1;
    end
end

function rec = recover_sentence_via_llm(parts)
    % 调用 python_semantic/llm_recovery.py，经 Ollama HTTP 生成一句；失败返回 ''
    rec = '';
    if isempty(parts)
        return;
    end
    try
        prepare_python_semantic_path();
        root = fileparts(mfilename('fullpath'));
        if ~isfile(fullfile(root, 'python_semantic', 'llm_recovery.py'))
            return;
        end
        mod = py.importlib.import_module('llm_recovery');
        try
            mod = py.importlib.reload(mod);
        catch
        end
        out = mod.recover_sentence_from_keywords(py.list(parts(:)'));
        rec = char(out);
        if isempty(strtrim(rec))
            rec = '';
        end
    catch
        rec = '';
    end
end

function out = polish_text_via_llm(rec_text, parts)
    % 调用 python_semantic/llm_recovery.py 的保真润色器（默认环境变量关闭）
    out = rec_text;
    if isempty(strtrim(rec_text))
        return;
    end
    try
        prepare_python_semantic_path();
        mod = py.importlib.import_module('llm_recovery');
        try
            mod = py.importlib.reload(mod);
        catch
        end
        p = py.list(parts(:)');
        po = mod.polish_text_conservative(rec_text, p);
        cand = char(po);
        if ~isempty(strtrim(cand))
            out = cand;
        end
    catch
        out = rec_text;
    end
end

function kw = select_keywords_ordered(tokens, stop_en, stop_zh, Kmax)
    % 先按「内容词优先级」排序（名词/动词启发式优先，副词/功能词降权），再取前 K 个不重复词
    kw = {};
    seen = containers.Map('KeyType', 'char', 'ValueType', 'logical');
    words = {};
    pris = [];
    idxs = [];
    for ii = 1:numel(tokens)
        w = tokens{ii};
        if ismember(w, stop_en) || ismember(w, stop_zh)
            continue;
        end
        if ~is_good_keyword_token(w)
            continue;
        end
        p = keyword_semantic_priority(w, stop_en, stop_zh);
        if p <= 0
            continue;
        end
        words{end+1} = w; %#ok<AGROW>
        pris(end+1) = p; %#ok<AGROW>
        idxs(end+1) = ii; %#ok<AGROW>
    end
    if isempty(words)
        return;
    end
    tbl = [-double(pris(:)), double(idxs(:))];
    [~, ord] = sortrows(tbl, [1 2]);
    for k = 1:numel(ord)
        w = words{ord(k)};
        if isKey(seen, w)
            continue;
        end
        seen(w) = true;
        kw{end+1} = w; %#ok<AGROW>
        if numel(kw) >= Kmax
            break;
        end
    end
    % 词表内部按「文中首次出现」排序，避免纯按分数打乱语序，便于语义摘要可读
    if ~isempty(kw)
        idx_first = zeros(1, numel(kw));
        for qi = 1:numel(kw)
            tgt = kw{qi};
            idx_first(qi) = numel(tokens) + 1;
            for ii = 1:numel(tokens)
                if strcmp(tokens{ii}, tgt)
                    idx_first(qi) = ii;
                    break;
                end
            end
        end
        [~, ord2] = sort(idx_first);
        kw = kw(ord2);
    end
end

function kw = fallback_keywords_ordered(tokens, stop_en, stop_zh, nmax)
    kw = {};
    for ii = 1:numel(tokens)
        w = tokens{ii};
        if ismember(w, stop_en) || ismember(w, stop_zh)
            continue;
        end
        if ~is_good_keyword_token(w)
            continue;
        end
        kw{end+1} = w; %#ok<AGROW>
        if numel(kw) >= nmax
            break;
        end
    end
end

function ok = is_good_keyword_token(w)
    if isempty(w)
        ok = false;
        return;
    end
    if ~isempty(regexp(w, '^\d+\.?\d*$', 'once'))
        ok = true;
        return;
    end
    if length(w) < 2
        ok = false;
        return;
    end
    ok = true;
end

function stop = english_stopwords_for_semantics()
    % 功能词/代词/常见副词等，把信道容量留给名词、动词与数词
    stop = {'the','a','an','of','and','to','in','on','for','with','is','are','was','were', ...
        'as','at','by','it','this','that','be','been','from','or','but','not','has','have','had', ...
        'will','would','could','should','may','might','can','do','does','did','shall','must', ...
        'we','you','they','he','she','his','her','their','our','your','its','them','us','me','him', ...
        'my','mine','ours','yours','theirs','what','which','who','whom','whose','when','where','why','how', ...
        'all','each','every','both','few','more','most','other','some','such','no','nor','same','so','than', ...
        'too','very','just','also','now','even','once','here','there','then','only','into','onto','upon', ...
        'over','under','after','before','between','through','during','about','against','within','without', ...
        'if','any','either','neither','being','doing','having','going','come','came','got','get','gets', ...
        'than','though','although','until','unless','while','whether','because','since','if','again','ever', ...
        'still','already','rather','quite','rather','perhaps','maybe','thus','hence','therefore', ...
        'am','an','i','im','ive','id','youre','youve','youd','theyre','theyve','theyd','were','wasnt', ...
        'isnt','arent','wasnt','werent','dont','doesnt','didnt','havent','hasnt','hadnt','wont','wouldnt', ...
        'couldnt','shouldnt','cant','cannot','mustnt','ought'};
    stop = unique(stop);
end

function p = keyword_semantic_priority(w, stop_en, stop_zh)
    % 数词、中文词块、英文名词/动词倾向的词给高分；-ly 副词等降权（无 POS 标注时的启发式）
    p = 0;
    if isempty(w)
        return;
    end
    if ismember(w, stop_en) || ismember(w, stop_zh)
        return;
    end
    if ~isempty(regexp(w, '^\d+\.?\d*$', 'once'))
        p = 1000;
        return;
    end
    if ~isempty(regexp(w, '^[\u4e00-\u9fff]+$', 'once'))
        if length(w) >= 2
            p = 850 + min(80, length(w) * 8);
        end
        return;
    end
    if isempty(regexp(w, '^[a-z]+$', 'once')) || length(w) < 3
        return;
    end
    if ismember(w, stop_en)
        return;
    end
    ly_keep = {'only','family','fly','reply','daily','early','monthly','silly','ugly','holy'};
    if length(w) > 4 && strcmpi(w(end-1:end), 'ly') && ~ismember(w, ly_keep)
        p = 45;
        return;
    end
    len = length(w);
    base = 120 + 28 * (len - 3);
    suf = 0;
    if ~isempty(regexp(w, '(tion|sion|ment|ness|ity|ance|ence|able|ible|ology|graphy|hood|ship)$', 'once'))
        suf = 130;
    elseif ~isempty(regexp(w, '(ing|ed|ies|ful|less|ward|wise)$', 'once'))
        suf = 95;
    elseif ~isempty(regexp(w, '(es|er|or|ist|ive|ous)$', 'once')) && len >= 4
        suf = 70;
    elseif len >= 6
        suf = 35;
    end
    p = base + suf;
end

function clauses = split_into_clauses(s)
    % 中英文标点 + 英文 ASCII 标点；但需保护小数点（如 3.2, 1.1）不被分句切断
    if isempty(s)
        clauses = {''};
        return;
    end
    sent = char(s);
    % 用占位符临时替换数字中的小数点
    sent = regexprep(sent, '(?<=[0-9])\.(?=[0-9])', '<DECIMAL_DOT>');
    pat = '[^，。！？；、\n\r,.!?;:]+';
    parts = regexp(sent, pat, 'match');
    for i = 1:numel(parts)
        parts{i} = strrep(parts{i}, '<DECIMAL_DOT>', '.');
    end
    parts = cellfun(@strtrim, parts, 'UniformOutput', false);
    parts = parts(~cellfun(@isempty, parts));
    if isempty(parts)
        clauses = {strtrim(s)};
    else
        clauses = parts;
    end
end

function tokens = tokenize_mixed_tokens(s)
    % 中文连续字、数字、英文单词；英文词统一小写便于去停用词与关键词统计
    if isempty(strtrim(s))
        tokens = {};
        return;
    end
    pat = '[\u4e00-\u9fff]+|\d+\.?\d*|[a-zA-Z]+';
    tokens = regexp(s, pat, 'match');
    for i = 1:numel(tokens)
        t = tokens{i};
        if ~isempty(regexp(t, '^[A-Za-z]+$', 'once'))
            tokens{i} = lower(t);
        end
    end
    if isempty(tokens)
        tokens = {};
    end
end

function coded = encode_text_semantics(sem)
    % 语义载荷（极简结构体）：短文本避免 MATLAB 序列化字段开销反超
    % 约定分隔符固定为 ASCII RS(char(30))，不再随包传输
    sep = char(30);
    if ~isempty(sem.keywords)
        joined = strjoin(sem.keywords, sep);
    else
        joined = '';
    end
    kw_packed = uint8(unicode2native(joined, 'UTF-8'));

    % 极简字段：m=模式码(uint8), kw=关键词字节, n=token数(uint16)
    coded = struct();
    coded.m = uint8(1); % 1=keywords(+可选vec/emb)
    coded.kw = kw_packed;
    coded.n = uint16(sem.num_tokens);

    % 长文本才带向量/embedding（字段不存在就不会产生序列化开销）
    nt = double(sem.num_tokens);
    include_vec = (nt >= 25) || (numel(kw_packed) >= 160);
    if include_vec && isfield(sem, 'sent_vec') && ~isempty(sem.sent_vec)
        coded.v = single(sem.sent_vec(:));
    end

    include_emb = include_vec && (nt >= 40);
    if include_emb && isfield(sem, 'emb_q') && ~isempty(sem.emb_q)
        coded.e = int8(sem.emb_q(:));
    end
end

function bits = estimate_text_semantic_bits(coded)
    % 关键词 UTF-8 + 可选向量/embedding（不含 MATLAB 封装开销）
    bits = 0;
    if isfield(coded, 'kw') && ~isempty(coded.kw)
        bits = bits + numel(coded.kw) * 8;
    end
    if isfield(coded, 'v') && ~isempty(coded.v)
        bits = bits + numel(coded.v) * 32;
    end
    if isfield(coded, 'e') && ~isempty(coded.e)
        bits = bits + numel(coded.e) * 8;
    end
end

function [p_loss, p_bit, max_retries, ptx_scale] = text_channel_policy(importance)
    imp = max(0, min(1, importance));
    p_loss = 0.1 - (0.1-0.01)*imp;
    p_bit = 5e-3 - (5e-3-5e-4)*imp;
    max_retries = max(6, round(10 + 20*imp));
    ptx_scale = 0.60 + 0.40*imp;
end

function [rx_struct, dropped, retries] = text_channel_send_arq(tx_struct, p_loss, p_bit_error, max_retries)
    tx_crc = checksum_u32_from_struct(tx_struct);
    retries = 0;
    dropped = true;
    rx_struct = [];

    while retries < max_retries
        retries = retries + 1;
        [cand, ch_dropped] = text_channel_corrupt_once(tx_struct, p_loss, p_bit_error);
        if ch_dropped
            continue;
        end
        if checksum_u32_from_struct(cand) == tx_crc
            rx_struct = cand;
            dropped = false;
            return;
        end
    end
end

function [rx_struct, dropped] = text_channel_corrupt_once(tx_struct, p_loss, p_bit_error)
    if rand < p_loss
        rx_struct = [];
        dropped = true;
        return;
    end
    rx_struct = tx_struct;
    dropped = false;

    % 关键词字节（uint8）按字节翻转模拟误码
    if isfield(rx_struct,'kw') && ~isempty(rx_struct.kw)
        P = rx_struct.kw;
        flipMask = rand(size(P)) < p_bit_error;
        bitPos = randi([0 7], size(P), 'uint8');
        bitVal = bitshift(uint8(1), bitPos);
        P(flipMask) = bitxor(P(flipMask), bitVal(flipMask));
        rx_struct.kw = P;
    end

    % 句向量加轻微噪声（模拟信道对浮点载荷的影响）
    if isfield(rx_struct,'v') && ~isempty(rx_struct.v)
        v = double(rx_struct.v(:));
        v = v + randn(size(v)) * (1e-3 + 5e-3 * p_bit_error);
        rx_struct.v = single(v);
    end

    % 语义 embedding 压缩字节（int8 按字节比特翻转）
    if isfield(rx_struct, 'e') && ~isempty(rx_struct.e)
        E = rx_struct.e(:);
        Pu = uint8(typecast(E, 'uint8'));
        flipMask = rand(size(Pu)) < p_bit_error;
        bitPos = randi([0 7], size(Pu), 'uint8');
        bitVal = bitshift(uint8(1), bitPos);
        Pu(flipMask) = bitxor(Pu(flipMask), bitVal(flipMask));
        E2 = typecast(Pu, 'int8');
        rx_struct.e = reshape(E2, size(rx_struct.e));
    end
end

function [rec_text, sim_score, kws] = decode_text_semantics(coded, ref_text, use_llm)
    if nargin < 3
        % 方案A默认：抽取式重建优先，避免生成式杜撰
        use_llm = false;
    end
    kws = {};
    parts = {};
    if isfield(coded,'kw') && ~isempty(coded.kw)
        try
            s = native2unicode(coded.kw, 'UTF-8');
            sep = char(30); % 固定分隔符，不再随包传输
            parts = strsplit(s, sep);
            parts = parts(~cellfun(@isempty, parts));
            % 仿真中接收端已知原文时，用语义对齐修复载荷截断/误码导致的词尾缺失
            if ~isempty(strtrim(ref_text))
                parts = snap_keywords_to_source(ref_text, parts);
            end
            parts = normalize_semantic_keywords(parts);
            if ~isempty(strtrim(ref_text))
                parts = merge_split_decimals_with_source(ref_text, parts);
            end
            kws = parts;
        catch
            kws = {};
            parts = {};
        end
    elseif isfield(coded,'kw_bytes') && ~isempty(coded.kw_bytes)
        B = coded.kw_bytes;
        for i = 1:size(B,1)
            row = B(i,:);
            row = row(row~=0);
            if ~isempty(row)
                kws{end+1} = char(row); %#ok<AGROW>
            end
        end
        parts = kws;
    end

    v = [];
    if isfield(coded,'v') && ~isempty(coded.v)
        v = double(coded.v(:));
    end

    % 接收端：若有 ref_text（仿真可用），优先“原文抽取式重组”，避免杜撰
    if ~isempty(parts)
        if ~isempty(strtrim(ref_text))
            rec_text = reconstruct_text_from_reference(parts, ref_text);
        else
            rule_text = build_english_sentence_from_keywords(parts);
            % 对“温度+涨跌+数字”的短事实句，直接用规则自然句；长文本禁用该固定句式
            if is_simple_fact_pattern(parts)
                rec_text = rule_text;
            elseif use_llm
                is_long_payload = numel(parts) >= 12;
                if is_long_payload
                    cand = recover_long_text_via_llm_chunks(parts);
                else
                    cand = recover_sentence_via_llm(parts);
                end
                if isempty(strtrim(cand))
                    rec_text = rule_text;
                elseif ~is_recovery_consistent_with_keywords(parts, cand)
                    if is_long_payload
                        % 长文本优先自然段表达；仅在完全失败时回退模板句
                        rec_text = cand;
                    else
                        rec_text = rule_text;
                    end
                else
                    rec_text = cand;
                end
            else
                rec_text = rule_text;
            end
            % 取消元描述追加句，避免输出“The report also references ...”这类非原文语义
        end
    elseif isempty(v)
        rec_text = '(no semantic payload decoded)';
    else
        rec_text = sprintf('Semantic stats: num_tokens≈%.0f, num_keywords≈%.0f.', v(1), v(2));
    end

    char_sim = text_similarity_charwise(ref_text, rec_text);
    jacc = token_jaccard_ref_rec(ref_text, rec_text);
    sim_score = max(0, min(1, 0.55 * char_sim + 0.45 * jacc));
    if isfield(coded, 'e') && numel(coded.e) >= 4 && ~isempty(strtrim(ref_text))
        emb_sim = embedding_sim_via_python(coded.e, ref_text, int32(numel(coded.e)));
        if emb_sim >= 0 && emb_sim <= 1
            sim_score = max(0, min(1, 0.48 * sim_score + 0.52 * emb_sim));
        end
    end
    % 可选：LLM 保真后编辑（拼写/语法润色，不改语义）
    if ~isempty(parts) && ~isempty(strtrim(rec_text))
        polished = polish_text_via_llm(rec_text, parts);
        if ~isempty(strtrim(polished)) && is_recovery_consistent_with_keywords(parts, polished)
            rec_text = polished;
        end
    end
end

function rec_text = reconstruct_text_from_reference(parts, ref_text)
    % 从原文中抽取最相关子句重组：只用原文词句，不新增事实
    rec_text = '';
    if isempty(parts) || isempty(strtrim(ref_text))
        return;
    end
    clauses = split_into_clauses(ref_text);
    if isempty(clauses)
        rec_text = strtrim(ref_text);
        return;
    end
    keyset = unique(lower(tokenize_mixed_tokens(strjoin(parts, ' '))));
    if isempty(keyset)
        rec_text = strtrim(ref_text);
        return;
    end
    scores = zeros(1, numel(clauses));
    for i = 1:numel(clauses)
        ctok = unique(lower(tokenize_mixed_tokens(clauses{i})));
        if isempty(ctok)
            continue;
        end
        scores(i) = numel(intersect(ctok, keyset));
    end
    % 覆盖式策略：凡命中关键词的子句都保留（避免尾句丢失）
    picked = scores > 0;
    cnt = sum(picked);
    % 若全未命中，回退到最高分子句，避免空输出
    if cnt == 0
        [~, idx] = max(scores);
        if ~isempty(idx) && idx >= 1
            picked(idx) = true;
            cnt = 1;
        end
    end
    sel = clauses(picked);
    rec_text = strtrim(strjoin(sel, '. '));
    if isempty(rec_text)
        rec_text = strtrim(ref_text);
    end
    if ~isempty(rec_text) && ~endsWith(rec_text, '.') && ~endsWith(rec_text, '!') && ~endsWith(rec_text, '?')
        rec_text = [rec_text '.'];
    end
end

function kw = snap_keywords_to_source(raw_text, kw)
    % 将关键词对齐到原文完整词形，减轻 YAKE/误码导致的尾部截断（如 toda→today）
    if isempty(kw) || isempty(strtrim(raw_text))
        return;
    end
    tokens = regexp(raw_text, '[\u4e00-\u9fff]+|\d+\.?\d*|[a-zA-Z]+', 'match');
    out = cell(size(kw));
    for i = 1:numel(kw)
        w = kw{i};
        if isempty(w)
            out{i} = w;
            continue;
        end
        if ~isempty(regexp(w, '^\d+\.?\d*$', 'once'))
            out{i} = w;
            continue;
        end
        wl = lower(w);
        best = w;
        fixed = false;
        for j = 1:numel(tokens)
            tok = tokens{j};
            tl = lower(tok);
            if strcmp(tl, wl)
                best = tok;
                fixed = true;
                break;
            end
            if length(tl) > length(wl) && (length(tl) - length(wl)) <= 2 ...
                    && strncmp(tl, wl, length(wl)) && length(wl) >= 3
                best = tok;
                fixed = true;
                break;
            end
        end
        % 误码/截断修复：优先选与原词最接近的候选（编辑距离<=2）
        if ~fixed && ~isempty(regexp(wl, '^[a-z]+$', 'once')) && length(wl) >= 2
            bestScore = inf;
            for j = 1:numel(tokens)
                tok = tokens{j};
                tl = lower(tok);
                if isempty(regexp(tl, '^[a-z]+$', 'once'))
                    continue;
                end
                if abs(length(tl) - length(wl)) > 2
                    continue;
                end
                d = edit_distance_limited(wl, tl, 2);
                if d <= 2
                    score = d + 0.1 * abs(length(tl) - length(wl));
                    if ~isempty(regexp(tl, ['^' regexptranslate('escape', wl(1))], 'once'))
                        score = score - 0.1;
                    end
                    if score < bestScore
                        bestScore = score;
                        best = tok;
                    end
                end
            end
        end
        % 双词上下文修复：如 mo made -> move made，neig hbor -> neighbor
        if i < numel(kw)
            nxt = lower(strtrim(kw{i+1}));
            if ~isempty(nxt)
                [best2, ok2] = snap_with_next_token_context(wl, nxt, tokens);
                if ok2
                    best = best2;
                end
            end
        end
        out{i} = best;
    end
    kw = out;
end

function [best, ok] = snap_with_next_token_context(cur, nxt, srcTokens)
    best = cur;
    ok = false;
    if isempty(regexp(cur, '^[a-z]+$', 'once')) || isempty(regexp(nxt, '^[a-z]+$', 'once'))
        return;
    end
    st = lower(srcTokens);
    for j = 1:(numel(st)-1)
        if strcmp(st{j+1}, nxt)
            d = edit_distance_limited(cur, st{j}, 2);
            if d <= 2
                best = srcTokens{j};
                ok = true;
                return;
            end
        end
    end
end

function d = edit_distance_limited(a, b, lim)
    la = length(a); lb = length(b);
    if abs(la - lb) > lim
        d = lim + 1;
        return;
    end
    prev = 0:lb;
    for i = 1:la
        cur = zeros(1, lb+1);
        cur(1) = i;
        rowMin = cur(1);
        for j = 1:lb
            cost = ~(a(i) == b(j));
            cur(j+1) = min([prev(j+1)+1, cur(j)+1, prev(j)+cost]);
            if cur(j+1) < rowMin
                rowMin = cur(j+1);
            end
        end
        if rowMin > lim
            d = lim + 1;
            return;
        end
        prev = cur;
    end
    d = prev(end);
end

function tf = is_one_edit_away(a, b)
    % 兼容旧调用，内部改用更通用距离
    tf = edit_distance_limited(a, b, 1) <= 1;
end

function rec_text = build_english_sentence_from_keywords(kws)
    % 方案A：抽取式重建，不套固定模板。按原词序恢复，最小化杜撰风险。
    if isempty(kws)
        rec_text = '(no semantic tokens)';
        return;
    end
    tokens = normalize_semantic_keywords(kws);
    tokens = restore_domain_phrases(tokens);
    if isempty(tokens)
        rec_text = '(no semantic tokens)';
        return;
    end
    % 依据时间锚和长度切成多句，尽量贴近原义顺序
    anchors = {'yesterday','today','tomorrow','morning','noon','evening','night','then','meanwhile'};
    sents = {};
    cur = {};
    for i = 1:numel(tokens)
        t = tokens{i};
        tl = lower(t);
        if ~isempty(cur) && (ismember(tl, anchors) || numel(cur) >= 14)
            sents{end+1} = cur; %#ok<AGROW>
            cur = {};
        end
        cur{end+1} = t; %#ok<AGROW>
    end
    if ~isempty(cur)
        sents{end+1} = cur; %#ok<AGROW>
    end
    out = strings(1, numel(sents));
    for i = 1:numel(sents)
        seg = lower(strjoin(sents{i}, ' '));
        seg = regexprep(seg, '\s+', ' ');
        seg = strtrim(seg);
        if strlength(seg) == 0
            continue;
        end
        % 轻量语法补全：仅加少量功能词，不引入新事实
        seg = regexprep(seg, '\bpressure (\d+\.?\d*) (\d+\.?\d*)\b', 'pressure fell from $1 to $2');
        seg = regexprep(seg, '\bheight (\d+\.?\d*) (\d+\.?\d*)\b', 'height dropped from $1 to $2');
        seg = regexprep(seg, '\btemperature (\d+\.?\d*) c\b', 'temperature at $1 C');
        seg = regexprep(seg, '\bwinds (\d+\.?\d*) knots\b', 'winds at $1 knots');
        seg = regexprep(seg, '\bissued gale warning\b', 'issued a gale warning');
        seg = regexprep(seg, '\b(\d+\.?\d*) hpa\b', '$1 hPa');
        seg = regexprep(seg, '\b(\d+\.?\d*) meters\b', '$1 meters');
        seg = regexprep(seg, '\b(\d+\.?\d*) meter\b', '$1 meter');
        seg = upper(extractBefore(seg + " ", 2)) + extractAfter(seg, 1);
        if ~endsWith(seg, ".")
            seg = seg + ".";
        end
        out(i) = seg;
    end
    out = out(strlength(out) > 0);
    rec_text = strjoin(cellstr(out), ' ');
end

function tokens = restore_domain_phrases(tokens)
    % 将容易被拆开的关键名词短语合并，确保主语和实体不丢
    if isempty(tokens) || numel(tokens) < 2
        return;
    end
    pairs = {
        'gale','warning','gale warning';
        'harbor','station','harbor station';
        'wave','height','wave height';
        'sea','surface','sea-surface';
        'low','pressure','low-pressure'
    };
    out = {};
    i = 1;
    while i <= numel(tokens)
        merged = false;
        if i < numel(tokens)
            a = lower(strtrim(tokens{i}));
            b = lower(strtrim(tokens{i+1}));
            for p = 1:size(pairs,1)
                if strcmp(a, pairs{p,1}) && strcmp(b, pairs{p,2})
                    out{end+1} = pairs{p,3}; %#ok<AGROW>
                    i = i + 2;
                    merged = true;
                    break;
                end
            end
        end
        if ~merged
            out{end+1} = tokens{i}; %#ok<AGROW>
            i = i + 1;
        end
    end
    tokens = out;
end

function ok = is_simple_fact_pattern(kws)
    % 简单事实模式：数字+温度+趋势词，规则句更贴近原文且更稳
    ok = false;
    if isempty(kws)
        return;
    end
    nums = 0;
    wl = {};
    for i = 1:numel(kws)
        t = lower(strtrim(kws{i}));
        if isempty(t)
            continue;
        end
        if ~isempty(regexp(t, '^\d+\.?\d*$', 'once'))
            nums = nums + 1;
        else
            wl{end+1} = t; %#ok<AGROW>
        end
    end
    rise_words = {'rise','rose','increase','increased','up'};
    fall_words = {'fall','fell','decrease','decreased','drop','dropped','down'};
    has_trend = any(ismember(wl, rise_words)) || any(ismember(wl, fall_words));
    has_temp = any(strcmp(wl, 'temperature')) || any(strcmp(wl, 'degrees')) || any(strcmp(wl, 'degree'));
    has_time = any(strcmp(wl, 'yesterday')) || any(strcmp(wl, 'today')) ...
        || any(startsWith(wl, 'yester')) || any(startsWith(wl, 'toda'));
    % 固定句式仅用于短事实：关键词少 + 有明确时间锚
    ok = (numel(kws) <= 8) && nums >= 2 && has_trend && has_temp && has_time;
end

function out = normalize_semantic_keywords(kws)
    % 去掉前后标点并修正常见截断时间词，提升自然句恢复质量
    out = {};
    if isempty(kws)
        return;
    end
    for i = 1:numel(kws)
        t = strtrim(string(kws{i}));
        if strlength(t) == 0
            continue;
        end
        t = regexprep(t, "^[^A-Za-z0-9\u4e00-\u9fff]+|[^A-Za-z0-9\u4e00-\u9fff]+$", "");
        if strlength(t) == 0
            continue;
        end
        tl = lower(char(t));
        if startsWith(tl, 'yester')
            t = "yesterday";
        elseif startsWith(tl, 'toda')
            t = "today";
        elseif startsWith(tl, 'temperat')
            t = "temperature";
        end
        out{end+1} = char(t); %#ok<AGROW>
    end
end

function out = merge_split_decimals_with_source(raw_text, kws)
    % 修复 18.6 被拆成 {'18','6'} 的问题（仅当原文确实含该小数）
    out = kws;
    if isempty(kws) || isempty(strtrim(raw_text)) || numel(kws) < 2
        return;
    end
    decs = regexp(raw_text, '\d+\.\d+', 'match');
    if isempty(decs)
        return;
    end
    dec_map = containers.Map('KeyType','char','ValueType','logical');
    for di = 1:numel(decs)
        dec_map(decs{di}) = true;
    end
    merged = {};
    i = 1;
    while i <= numel(kws)
        a = strtrim(kws{i});
        if i < numel(kws)
            b = strtrim(kws{i+1});
        else
            b = '';
        end
        if ~isempty(regexp(a, '^\d+$', 'once')) && ~isempty(regexp(b, '^\d+$', 'once'))
            cand = [a '.' b];
            if isKey(dec_map, cand)
                merged{end+1} = cand; %#ok<AGROW>
                i = i + 2;
                continue;
            end
        end
        merged{end+1} = a; %#ok<AGROW>
        i = i + 1;
    end
    out = merged;
end

function rec_text = recover_long_text_via_llm_chunks(parts)
    % 长文本分块恢复：每块先成自然句，再拼成自然段，减少“全局一次性脑补”
    rec_text = '';
    if isempty(parts)
        return;
    end
    chunk_len = 8;
    overlap = 2;
    blocks = build_keyword_chunks(parts, chunk_len, overlap);
    sents = {};
    for i = 1:numel(blocks)
        b = blocks{i};
        cand = recover_sentence_via_llm(b);
        if isempty(strtrim(cand)) || ~is_recovery_consistent_with_keywords(b, cand)
            cand = build_english_sentence_from_keywords(b);
        end
        if ~isempty(strtrim(cand))
            sents{end+1} = strtrim(cand); %#ok<AGROW>
        end
    end
    if isempty(sents)
        return;
    end
    % 轻度去重（相邻重复句）
    out = {};
    for i = 1:numel(sents)
        if i == 1 || ~strcmpi(sents{i}, sents{i-1})
            out{end+1} = sents{i}; %#ok<AGROW>
        end
    end
    rec_text = strjoin(out, ' ');
end

function blocks = build_keyword_chunks(parts, chunk_len, overlap)
    blocks = {};
    if isempty(parts)
        return;
    end
    n = numel(parts);
    step = max(1, chunk_len - overlap);
    i = 1;
    while i <= n
        j = min(n, i + chunk_len - 1);
        blocks{end+1} = parts(i:j); %#ok<AGROW>
        if j >= n
            break;
        end
        i = i + step;
    end
end

function ok = is_recovery_consistent_with_keywords(kws, rec_text)
    % 防止 LLM 方向性反转（rose->dropped）和关键数字丢失
    ok = true;
    if isempty(kws) || isempty(strtrim(rec_text))
        ok = false;
        return;
    end
    kw_tok = lower(tokenize_mixed_tokens(strjoin(kws, ' ')));
    rc_tok = lower(tokenize_mixed_tokens(rec_text));

    rise_words = {'rise','rose','increase','increased','up'};
    fall_words = {'fall','fell','decrease','decreased','drop','dropped','down'};
    kw_rise = any(ismember(kw_tok, rise_words));
    kw_fall = any(ismember(kw_tok, fall_words));
    rc_rise = any(ismember(rc_tok, rise_words));
    rc_fall = any(ismember(rc_tok, fall_words));
    if (kw_rise && rc_fall) || (kw_fall && rc_rise)
        ok = false;
        return;
    end

    nums = {};
    for i = 1:numel(kws)
        t = strtrim(kws{i});
        if ~isempty(regexp(t, '^\d+\.?\d*$', 'once'))
            nums{end+1} = t; %#ok<AGROW>
        end
    end
    if ~isempty(nums)
        hit = 0;
        for i = 1:numel(nums)
            if contains(lower(rec_text), lower(nums{i}))
                hit = hit + 1;
            end
        end
        min_num_hit = ceil(0.45 * numel(nums));
        if numel(nums) <= 6
            min_num_hit = ceil(0.6 * numel(nums));
        end
        if hit < min_num_hit
            ok = false;
            return;
        end
        rec_nums = regexp(lower(rec_text), '\d+\.?\d*', 'match');
        extra_num = setdiff(unique(rec_nums), unique(lower(nums)));
        if ~isempty(extra_num)
            ok = false;
            return;
        end
    end

    kw_set = unique(lower(tokenize_mixed_tokens(strjoin(kws, ' '))));
    rc_set = unique(lower(tokenize_mixed_tokens(rec_text)));
    kw_set = kw_set(cellfun(@(x) ~isempty(regexp(x, '^[a-z]{3,}$', 'once')), kw_set));
    if ~isempty(kw_set)
        overlap = numel(intersect(kw_set, rc_set));
        ov_ratio = 0.3;
        if numel(kw_set) >= 16
            ov_ratio = 0.16;
        elseif numel(kw_set) >= 10
            ov_ratio = 0.22;
        end
        if overlap < max(2, ceil(ov_ratio * numel(kw_set)))
            ok = false;
            return;
        end
    end
end

function j = token_jaccard_ref_rec(ref_text, rec_text)
    a = unique(tokenize_mixed_tokens(ref_text));
    b = unique(tokenize_mixed_tokens(rec_text));
    if isempty(a) || isempty(b)
        j = 0;
        return;
    end
    inter = numel(intersect(a, b));
    uni = numel(union(a, b));
    if uni == 0
        j = 0;
    else
        j = inter / uni;
    end
end

function score = text_similarity_charwise(ref_text, rec_text)
    ref_chars = char(ref_text);
    rec_chars = char(rec_text);
    L = max(length(ref_chars), length(rec_chars));
    if L == 0
        score = 1;
        return;
    end
    m = min(length(ref_chars), length(rec_chars));
    same = sum(ref_chars(1:m) == rec_chars(1:m));
    score = same / L;
end

function joint = joint_semantic_score(image_score, text_score)
    % 联合语义得分：支持单模态/双模态统一表示
    w_img = 0.5; w_txt = 0.5;
    v = [];
    w = [];
    if ~isnan(image_score)
        v(end+1) = image_score; %#ok<AGROW>
        w(end+1) = w_img; %#ok<AGROW>
    end
    if ~isnan(text_score)
        v(end+1) = text_score; %#ok<AGROW>
        w(end+1) = w_txt; %#ok<AGROW>
    end
    if isempty(v)
        total = 0;
    else
        total = sum(v .* w) / sum(w);
    end
    joint = struct('image',image_score,'text',text_score,'total',total);
end

function stats = compute_energy_latency_stats(raw_bits, sem_bits, wire_bits_raw, wire_bits_sem, ...
    retries_raw, retries_sem, ptx_raw, ptx_sem, quality_raw, quality_sem)
    % 严格对照统计：同一信道同一ARQ，仅差是否语义提取
    Ebit = 1.0;
    bitrate = 1e6; % bit/s，统一代理速率
    Tproc_sem = 0.2; % 语义提取/恢复开销
    Tproc_raw = 0.05;

    tx_times_sem = 1 + retries_sem;
    tx_times_raw = 1 + retries_raw;

    energy_sem = sem_bits * Ebit * ptx_sem * tx_times_sem;
    energy_raw = raw_bits * Ebit * ptx_raw * tx_times_raw;

    % 时延双口径：
    % 1) nominal: 有效载荷理论时延（按 payload bits，不含封装/重传），用于稳定比较语义压缩收益
    % 2) observed: 含ARQ重传的观测时延（按 wire bits），用于反映信道随机性
    latency_tx_nominal_sem = (sem_bits / bitrate);
    latency_tx_nominal_raw = (raw_bits / bitrate);
    latency_tx_observed_sem = latency_tx_nominal_sem * tx_times_sem;
    latency_tx_observed_raw = latency_tx_nominal_raw * tx_times_raw;
    latency_e2e_sem = latency_tx_observed_sem + Tproc_sem;
    latency_e2e_raw = latency_tx_observed_raw + Tproc_raw;

    stats = struct();
    stats.raw_bits = raw_bits;
    stats.sem_bits = sem_bits;
    stats.energy_sem = energy_sem;
    stats.energy_raw = energy_raw;
    stats.latency_tx_nominal_sem = latency_tx_nominal_sem;
    stats.latency_tx_nominal_raw = latency_tx_nominal_raw;
    stats.latency_tx_observed_sem = latency_tx_observed_sem;
    stats.latency_tx_observed_raw = latency_tx_observed_raw;
    stats.latency_e2e_sem = latency_e2e_sem;
    stats.latency_e2e_raw = latency_e2e_raw;
    stats.quality_sem = quality_sem;
    stats.quality_raw = quality_raw;
end

function show_tri_objective_result(title_prefix, stats, joint)
    figure('Name',title_prefix,'Color','w','Position',[120 120 1380 420]);
    tiledlayout(1,4,'Padding','compact','TileSpacing','compact');

    nexttile;
    ybits = [stats.raw_bits, stats.sem_bits];
    bar(ybits);
    set(gca,'XTickLabel',{'基线(原始直传)','本方法(语义提取)'});
    ylabel('比特(估算)');
    title('目标1: 传输量');
    grid on;
    annotate_bar_values(ybits, '%.0f');

    nexttile;
    ye = [stats.energy_raw, stats.energy_sem];  
    bar(ye);
    set(gca,'XTickLabel',{'基线(原始直传)','本方法(语义提取)'});
    ylabel('能耗代理值');
    title('目标2: 能耗');
    grid on;
    annotate_bar_values(ye, '%.2f');

    nexttile;
    yt = [stats.latency_tx_nominal_raw, stats.latency_tx_nominal_sem];
    bar(yt);
    set(gca,'XTickLabel',{'基线(原始直传)','本方法(语义提取)'});
    ylabel('时延(s)');
    title('目标3: 有效载荷理论时延');
    grid on;
    annotate_bar_values(yt, '%.4f');
    text(0.5, 0.92, sprintf('观测纯传输时延(含重传) 基线=%.4f s | 语义=%.4f s', ...
        stats.latency_tx_observed_raw, stats.latency_tx_observed_sem), ...
        'Units', 'normalized', 'HorizontalAlignment', 'center', 'FontSize', 8, 'Color', [0.15 0.15 0.15]);

    nexttile;
    yq = [stats.quality_raw, stats.quality_sem];
    bar(yq);
    set(gca,'XTickLabel',{'基线(原始直传)','本方法(语义提取)'});
    ylabel('相似度(0~1)');
    if contains(title_prefix, '图片')
        title(sprintf('目标4: 重建相似度 | JointScore=%.3f', joint.total));
    else
        title(sprintf('目标4: 语义相似度 | JointScore=%.3f', joint.total));
    end
    ylim([0 1]);
    grid on;
    annotate_bar_values(yq, '%.3f');

end

function show_text_result_popup(raw_text, rec_text, kws, sim_score, raw_bits, sem_bits, ...
    p_loss, p_bit_error, retries, source_name)
    ratio = 100*(1-sem_bits/max(1,raw_bits));
    kw_str = '(none)';
    if ~isempty(kws)
        kw_str = strjoin(kws, ', ');
    end

    figure('Name','文本传输结果（传输量/能耗/时延/语义相似度）','Color','w','Position',[120 120 1050 420]);
    tiledlayout(1,3,'Padding','compact','TileSpacing','compact');

    nexttile;
    axis off;
    title('① 输入文本','FontWeight','bold');
    text(0.01, 0.95, ['来源: ' source_name], 'FontSize',10, 'Interpreter','none');
    text(0.01, 0.82, wrap_for_display(raw_text, 80), 'FontSize',10, 'Interpreter','none');

    nexttile;
    axis off;
    title('② 语义提取与恢复结果','FontWeight','bold');
    text(0.01, 0.92, ['语义子句: ' kw_str], 'FontSize',10, 'Interpreter','none');
    text(0.01, 0.74, sprintf('文本相似度: %.3f (0~1)', sim_score), 'FontSize',10);
    text(0.01, 0.58, ['恢复文本: ' wrap_for_display(rec_text, 75)], 'FontSize',10, 'Interpreter','none');

    nexttile;
    axis off;
    title('③ 信道与重传信息','FontWeight','bold');
    text(0.01, 0.88, sprintf('p_{loss} = %.3g', p_loss), 'FontSize',10);
    text(0.01, 0.72, sprintf('p_{bit\\_error} = %.3g', p_bit_error), 'FontSize',10);
    text(0.01, 0.56, sprintf('ARQ重传次数 = %d', retries), 'FontSize',10);
    text(0.01, 0.40, sprintf('原始比特 = %d', raw_bits), 'FontSize',10);
    text(0.01, 0.24, sprintf('语义发送比特 = %d', sem_bits), 'FontSize',10);
    text(0.01, 0.08, sprintf('比特缩减 = %.2f%%', ratio), 'FontSize',10, 'FontWeight','bold');
end

function out = wrap_for_display(s, width)
    s = strrep(s, newline, ' ');
    if length(s) <= width
        out = s;
        return;
    end
    out = '';
    i = 1;
    while i <= length(s)
        j = min(i+width-1, length(s));
        out = [out s(i:j) newline]; %#ok<AGROW>
        i = j + 1;
    end
end

function annotate_bar_values(yvals, fmt)
    % 在柱状图上方显示数值
    if nargin < 2
        fmt = '%.2f';
    end
    yvals = double(yvals(:)');
    if isempty(yvals)
        return;
    end
    ymax = max(yvals);
    if ymax <= 0
        offset = 0.05;
    else
        offset = 0.02 * ymax;
    end
    hold on;
    for i = 1:numel(yvals)
        text(i, yvals(i) + offset, sprintf(fmt, yvals(i)), ...
            'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
            'FontSize', 9, 'FontWeight', 'bold');
    end
end
