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
