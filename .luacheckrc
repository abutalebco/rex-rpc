stds.rex = {
  read_globals = {
    "rex",
    "bit",
    "utf8",
    "buffer",
    string = {
      fields = { "pack", "unpack", "packsize" },
    },
    table = {
      fields = { "move", "pack", "unpack" },
    },
  },
}

std = "lua51+rex"
max_line_length = false
unused_args = false

files["tests/**/*.lua"] = {
  globals = { "rex", "string" },
}
