-- compile.lua
local input_file = arg[1] or "./sime.lua"
local output_file = arg[2] or "./dist/bytecode.lua"

if not input_file or not output_file then
    error("Usage: lua compile.lua input.lua output.luac")
end

-- 读取输入文件内容
local source = io.open(input_file, "r"):read("*a")

-- 编译源代码为函数
local func, err = load(source, input_file, "bt", _G)
if not func then
    error("Compilation failed: " .. err)
end

-- 生成字节码（去掉调试信息）
local bytecode = string.dump(func, true)

-- 写入输出文件
local f = assert(io.open(output_file, "wb"))
f:write(bytecode)
f:close()
