{
  config,
  pkgs,
  lib,
  ...
}:

let
  # gdb isn't supported on macOS, so debugging is Linux-only.
  inherit (pkgs.stdenv.hostPlatform) isLinux;

  # Pick the executable to debug with telescope (via telescope-ui-select).
  # `fd --no-ignore` so gitignored build directories are included.
  pickProgram.__raw = ''
    function()
      local files = vim.fn.systemlist({
        "${lib.getExe pkgs.fd}", "--type", "executable", "--no-ignore", "--exclude", ".git",
      })
      return coroutine.create(function(co)
        vim.ui.select(files, { prompt = "Executable" }, function(choice)
          coroutine.resume(co, choice and vim.fn.fnamemodify(choice, ":p") or require("dap").ABORT)
        end)
      end)
    end
  '';

  gdbConfigurations = [
    {
      type = "gdb";
      request = "launch";
      name = "Launch";
      program = pickProgram;
      args.__raw = ''
        function()
          return vim.split(vim.fn.input("Arguments: "), " ", { trimempty = true })
        end
      '';
      cwd = "\${workspaceFolder}";
      # gdb's equivalent of `stopOnEntry`
      stopAtBeginningOfMainSubprogram = false;
    }
    {
      type = "gdb";
      request = "attach";
      name = "Attach to process";
      program = pickProgram;
      # pick_process uses vim.ui.select, so this is a telescope picker.
      pid.__raw = ''
        function()
          return require("dap.utils").pick_process()
        end
      '';
      cwd = "\${workspaceFolder}";
    }
    # {
    #   type = "gdb";
    #   request = "attach";
    #   name = "Attach to gdbserver :1234";
    #   target = "localhost:1234";
    #   program = pickProgram;
    #   cwd = "\${workspaceFolder}";
    # }
  ];

  dap = action: "<cmd>lua require('dap').${action}()<cr>";
in
{
  plugins.dap = {
    enable = isLinux;

    # GDB >= 14 speaks the Debug Adapter Protocol natively.
    adapters.executables.gdb = lib.mkIf isLinux {
      command = lib.getExe pkgs.gdb;
      args = [
        "--interpreter=dap"
        "--eval-command"
        "set print pretty on"
      ];
    };

    configurations = lib.mkIf isLinux {
      c = gdbConfigurations;
      cpp = gdbConfigurations;
    };
  };

  plugins.dap-view = {
    enable = config.plugins.dap.enable;
    settings = {
      auto_toggle = true;
      winbar = {
        sections = [
          "watches"
          "scopes"
          "exceptions"
          "breakpoints"
          "threads"
          "repl"
          "disassembly"
        ];
        controls.enabled = true;
      };
    };
  };

  # Must be set up after dap-view so it can register its section.
  plugins.dap-disasm = {
    enable = config.plugins.dap.enable;
    callSetup = false;
  };
  plugins.dap-view.luaConfig.post = ''
    require("dap-disasm").setup({ dapview_register = true })
  '';

  # :Telescope dap {commands,configurations,list_breakpoints,variables,frames}
  extraPlugins = lib.mkIf config.plugins.dap.enable [ pkgs.vimPlugins.telescope-dap-nvim ];
  plugins.telescope.enabledExtensions = lib.mkIf config.plugins.dap.enable [ "dap" ];

  keymaps = lib.mkIf config.plugins.dap.enable [
    {
      key = "<F5>";
      action = dap "continue";
      options.desc = "Debug: Start/Continue";
    }
    {
      key = "<F10>";
      action = dap "step_over";
      options.desc = "Debug: Step Over";
    }
    {
      key = "<F11>";
      action = dap "step_into";
      options.desc = "Debug: Step Into";
    }
    {
      key = "<F12>";
      action = dap "step_out";
      options.desc = "Debug: Step Out";
    }
    {
      key = "<leader>db";
      action = dap "toggle_breakpoint";
      options.desc = "[D]ebug: Toggle [B]reakpoint";
    }
    {
      key = "<leader>dB";
      action.__raw = ''
        function()
          require("dap").set_breakpoint(vim.fn.input("Condition: "))
        end
      '';
      options.desc = "[D]ebug: Conditional [B]reakpoint";
    }
    {
      key = "<leader>dt";
      action = dap "terminate";
      options.desc = "[D]ebug: [T]erminate";
    }
    {
      key = "<leader>dv";
      action = "<cmd>DapViewToggle<cr>";
      options.desc = "[D]ebug: Toggle [V]iew";
    }
    {
      key = "<leader>dd";
      action = "<cmd>DapDisasm<cr>";
      options.desc = "[D]ebug: [D]isassembly";
    }
    {
      key = "<leader>sb";
      action = "<cmd>Telescope dap list_breakpoints<cr>";
      options.desc = "[S]earch [B]reakpoints";
    }
    {
      key = "<leader>sc";
      action = "<cmd>Telescope dap commands<cr>";
      options.desc = "[S]earch Debug [C]ommands";
    }
  ];
}
