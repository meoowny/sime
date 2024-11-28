local Lspconfig = {}

function Lspconfig.validate(config)
  if config == nil then return false
  elseif config.exec == nil then return false
  elseif config.name == nil then return false
  elseif config.ft == nil then return false
  elseif config.rootfiles == nil then return false
  else return true
  end
end

function Lspconfig.add(config)
  if not Lspconfig.validate(config) then return end
  if vim.fn.executable(config.exec) == 1 then
    local lsp = vim.api.nvim_create_augroup(config.name .. "_lsp", { clear = true })
    vim.api.nvim_create_autocmd("FileType", {
      pattern = config.ft,
      callback = function()
        local root_dir = vim.fs.dirname(vim.fs.find(config.rootfiles, {
          upward = true, path = vim.fs.dirname(vim.api.nvim_buf_get_name(0))
        })[1])
        local client = vim.lsp.start({
          name = config.name,
          cmd = { config.exec, unpack(config.params or {}) },
          root_dir = root_dir,
          settings = config.settings,
          -- .etc
        })
        if client ~= nil then
          vim.lsp.buf_attach_client(0, client)
        end
      end,
      group = lsp,
    })
  end
end

return Lspconfig
