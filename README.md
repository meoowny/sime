A simple input method with datrie based on file IO, instead of loading into memory on time.

待重构：将状态机换为消息-订阅机制（或观察者模式），将输入转化为一个任务队列，并在领取任务时进行简单优化，例如将多次翻页操作合并（另外需要为翻页操作提供缓存，向前翻页性能开销太大了）

期待的功能：
- [x] 码表反查
    - [x] 编码提示
- [ ] 可选符号
- [ ] 用户造词（添加一个 UserDB 的支持，rime 使用 LevelDB，但为了无依赖可以暂时考虑使用当前的 Trie 树）
- [x] 临时英文(case ignore)（需预先处理词典，将索引转小写，去除符号）
    - [x] 临时英文(无词典式)
- [ ] 历史记录
- [ ] 表情转换
    - [x] 可基于码表进行转换
    - [ ] OpenCC
- [-] 斜杠宏
    - [x] 已大体实现，需进一步完善使用场景，否则无法发挥全部价值
- [x] 词组自动编码
    - [x] 扩展词表
        - [x] 基本加载框架
        - [x] 重新设计加载选项
    - [x] UTF-8 码长计算与字符拆分
    - [x] 临时反查（仅为部分字设计）
- [x] 数字输入
- [ ] 词库支持权重或其他顺序调整方式（暂时不考虑支持，相同编码内支持按权重调整意义不大）
    - [x] 常用字前置（原排序会有不常用字在前置候选位，比如“会有”“常用”“前置”“候选”“设置”“选项”“后置”“字根”，宇浩方案将这个设置为常用字前置的开关，所有含不常用字的选项后置）
    - [ ] 权重排序

- [x] 由于未知原因，反查码表的生成具有随机性（Lua 的 pairs 遍历顺序不固定）
存储历史数据，以在加载词库时提前加载部分缓存区
为子节点的存储提供缓存（这个比较有用，要节省空间可以使用位图）
- [x] 为什么不用读时加载的方法，节省 parse 的时间
- [ ] Sarray 与 Farray/Warray 相比效率如何，留哪个
- 合并 key 和 value 会大幅增加检索的压力（引入了大量检索无关节点）
    - [x] 文件头树数为 1 时，表示 key 和 value 合并，完成后更新一下版本号
    - [x] 对应地，Dict 添加 meta 属性，调用 new 方法时传入相关配置
    - [ ] 但是否可以增加 next 树来减少检索压力，相关设置放在标志位里
        - [x] 当前 findAvailableBase 用于构建 next 树时空间利用率较低，如果要从父节点的 base 前开始找的话，注意如下两点：
            - [x] findAvailableBase 函数内注意不能在 new_base 等于原 base 时返回
            - [x] rebase 遍历子节点的顺序需要倒置，否则靠后节点优先迁移可能会直接覆盖未迁移的靠前节点
            - 空间利用率高的情况下总节点应该约等于叶子节点数量
        - 空间利用率就是下不来，英文词库 70% 的空间未被利用
            - [ ] 直接用数组存，用二分找
- [ ] 文件头添加 XXHash 后可以作为词典管理的键值
- [x] 词典转换为文本文件
- [x] Farray 的长度获取不应直接获取文件长度，考虑直接断言 length 必须存在，或从文件中读取长度信息（与 load 方法中的操作冗余）
- menu.input 可以用一个栈维护
    - [ ] 提供批量处理接口，可以额外提供一个用户指令以支持 ctrl-r= 下以命令行同款方式进行输入（主要是应对命令模式下无法默认启用 lmap）
- [ ] 使用 vim.re 改善当前 algebra 的性能（作为可选项）
- [ ] 完善 DictManager
    - [ ] 为 DictManager 提供一个缓存池（或称字典生命周期管理），用字典哈希索引
    - [ ] load 时优先检查是否命中缓存（但只针对只读的情况）
    - [ ] 如何处理可写的字典
    - [ ] 更加优雅地加载反查码表

- [x] 提供 status 方法，提供 is_active 属性
- [ ] session 管理(one usage: for close method)
- [ ] 添加光标移动功能（将现有 navigate 更名，光标移动为 navigate）

在前端部分添加寄存器操作逻辑？
添加去重过滤器

- [x] nvim_buf_set_extmark

（宏模式下可将摸鱼内容放在候选处，将 jk 等键映射为翻页键）
哈希表： https://zhuanlan.zhihu.com/p/29978566167

## 一些输入法的碎碎念

- 大力扩展宏的功能，将输入法抽象为一个单文本流输入、多文本项输出的 IO 模型，通过 RPC 调用更多应用（管理好生命周期）（或概括为 CLI API 自然语言 等文本指令调用），进而扩展出如下功能：
  - TodoList
    - 要能开命名空间（打标签或分类）
  - 查询功能（1 系统、天气等，需要使用特定 API 或配合特定 workflow）
  - 模拟 less 摸鱼用
  - 模拟 shell
    - 调用播放器
  - 背单词（
  - 炒股（
- 利用好候选注解功能，可以提供一个翻译功能
- 干支转换
- 课表

## 词库文件头

词库文件头设计：
- DATR 魔数：4 字节
- 主版本号+副版本号：4 字节
- 编码类型：2 字节
- 数据类型大小：1 字节
- 标志位：1 字节
    - 大端序还是小端序
    - 是否加载/存在反查码表
- Trie 数量：4 字节（不用这么多？一字节也够用的其实）
- 校验和：8 字节
- 保留字段：8 字节

新文件头设计（十六字节）：
- DA 魔数：2 字节
- 主版本号+副版本号：2 字节
- 编码类型：2 字节
- 数据类型大小|Trie 数量：1 字节
- 标志位：1 字节
    - 大端序还是小端序
    - 是否是反查码表（反查码表仅有一个树，base 指向原码表 key 树的叶子结点。后续可以为反查码表添加一个原码表哈希，用于确认传入的原码表是否合法）
    - 是否检查校验和
    - 是否做 DATrie 的合法性检查
    - 是否压缩（不打算做压缩）
- 校验和：8 字节（是否需要）
    - 使用 CRC-32 还是 Adler-32
    - 使用 CRC 算法的话可以为每个数组添加一个校验和，文件头中不出现或仅作为文件头的校验和：https://www.cnblogs.com/shwzh1990/p/14287027.html
    - Adler-32 就是字节和与求字节和中的过程和之和：https://blog.csdn.net/wdkirchhoff/article/details/40514867

## 待探索点

:h msgpack.vim-content
vim.rpcrequest()
vim.rpcnotify()
job.start(['prog', 'arg1', 'arg2'], {'rpc': v:true})
vim.mpack vim.json

输入法技术点：
- 数据库（可选）与内存数据库（DATrie）
- 配置解析
- 远程调用（gRPC，或 Nvim 内置的 MsgPack）

远程调用还可以考虑自己实现一套简单的协议，用 luv 提供的 TCP 相关接口。
socket 编程以实践计网内容。

## 一些链接

https://github.com/ziglana/gRPC-zig
https://grpc.org.cn/docs/languages/
https://github.com/zigcc/zig-msgpack
https://github.com/jinzhongjia/znvim （WIP）
https://github.com/zigcc/zig-msgpack
https://github.com/rockorager/msgpack-zig

https://github.com/rxi/json.lua
http://dkolf.de/dkjson-lua/

nvim 的 RPC Demo：[nvr](https://github.com/mhinz/neovim-remote)

