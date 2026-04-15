function test_python_semantic()
%TEST_PYTHON_SEMANTIC 一键验证 Python 语义关键词（与 untitled 使用同一套 python_semantic）
%
% 用法：在 MATLAB 命令窗口执行
%   test_python_semantic

    root = fileparts(mfilename('fullpath'));
    pydir = fullfile(root, 'python_semantic');
    if ~isfolder(pydir)
        error('未找到目录: %s', pydir);
    end

    try
        s = py.importlib.import_module('site');
        usp = char(s.getusersitepackages());
        if isfolder(usp)
            py.sys.path().insert(int32(0), usp);
        end
    catch
    end
    py.sys.path().insert(int32(0), pydir);

    m = py.importlib.import_module('semantic_extract');

    fprintf('\n--- 中文 ---\n');
    c1 = cell(m.extract_keywords('今天气温上升五度。', int32(8)));
    disp(c1);

    fprintf('\n--- 英文 ---\n');
    c2 = cell(m.extract_keywords('The temperature rose by 5 degrees to 20 today.', int32(8)));
    disp(c2);

    fprintf('\n--- LLM 恢复一句（需本机 Ollama 已启动且 ollama pull 过模型）---\n');
    try
        lr = py.importlib.import_module('llm_recovery');
        r = lr.recover_sentence_from_keywords(py.list(c2(:)'));
        fprintf('%s\n', char(r));
    catch ME
        fprintf('跳过: %s\n', ME.message);
    end

    fprintf('\ntest_python_semantic: OK\n\n');
end
