if vim.g.loaded_markdown_viewer then
  return
end
vim.g.loaded_markdown_viewer = true

local actions = { "open", "close" }

vim.api.nvim_create_user_command("MarkdownViewer", function(args)
  local viewer = require("markdown-viewer")
  if args.args == "" then
    viewer.toggle()
  elseif vim.tbl_contains(actions, args.args) then
    viewer[args.args]()
  else
    vim.notify("MarkdownViewer: unknown action: " .. args.args, vim.log.levels.ERROR)
  end
end, {
  nargs = "?",
  bar = true,
  desc = "Open or close the Markdown Preview",
  complete = function(lead)
    return vim.tbl_filter(function(action)
      return vim.startswith(action, lead)
    end, actions)
  end,
})
