## 当前架构

- 基础工具层
    - 类抽象
    - 字节处理
    - UTF-8
    - XXH64（含 64 位高精度模拟）
    - 字符集匹配
    - 杂项（排序，去重，生僻字确认）
    - LRU 缓存
    - 缓冲哈希写入类
    - 压缩算法实现
- 词典层
    - 数组
        - Farray 基于带缓冲区的文件句柄，只读
        - Marray 基于实时解析的内存数组，可写
        - Barray 基于 FFI 数组的实时解析内存数组，可写
        - Sarray 基于完全加载的字节数据，只读
    - 字典树实现
        - 构建与查询逻辑
        - 迭代器逻辑
    - 词典：定义词典文件格式，包装双数组字典树
    - 词典构建工具
        - 键值预处理
        - 构建工具
- 词典管理层
    - 管理器工厂：统一管理词典生命周期
    - 无额外逻辑实现
    - 权重模型实现
    - 宏词典
- 状态机实现层
- 状态管理层
    - 待重构
- 对外接口层

## librime 架构参考

[Deepwiki 参考](https://deepwiki.com/search/candidate_0ca93cf5-48fa-496e-be40-f6050fcd6ab3)

- Context
    - input
    - cursor_position
    - options
    - properties
    - Composition -> Segmentation -> vector<Segment> 每个 Segment 有一个 Menu
        - Status
            - kVoid
            - kGuess
            - kSelected
            - kConfirmed
        - start, end, length, tags
        - selected_index, prompt
        - Menu
            - (Page)
            - CandidateList = vector<Candidate> 缓存当前候选项
                - type, start, end, quality
                - implemented by:
                    - SimpleCandidate
                        - text, comment, preedit
                    - ShadowCandidate
                        - text, comment
                        - Candidate item, bool inherit_comment
                    - UniquifiedCandidate
                        - text, comment
                        - CandidateList items
                    - Phrase 等特定用途候选项
            - Translation 用于动态生成候选项
                - implemented by:
                    - UniqueTranslation
                    - FifoTranslation
                    - UnionTranslation
                    - MergedTranslation
                    - CacheTranslation
                    - DistinctTranslation
                    - PrefetchTranslation
            - MergedTranslation -> Translation

- Engine Core
- Dictionary
- Config
