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
  # `excludes` are extra fd `--exclude` globs.
  mkPickProgram =
    excludes:
    let
      fdCmd = [
        (lib.getExe pkgs.fd)
        "--type"
        "executable"
        "--no-ignore"
      ]
      ++ lib.concatMap (e: [
        "--exclude"
        e
      ]) ([ ".git" ] ++ excludes);
    in
    {
      __raw = ''
        function()
          local files = vim.fn.systemlist(${lib.nixvim.toLuaObject fdCmd})
          return coroutine.create(function(co)
            vim.ui.select(files, { prompt = "Executable" }, function(choice)
              coroutine.resume(co, choice and vim.fn.fnamemodify(choice, ":p") or require("dap").ABORT)
            end)
          end)
        end
      '';
    };

  gdbArgs = [
    "--interpreter=dap"
    "--eval-command"
    "set print pretty on"
  ];

  mkGdbConfigurations =
    { type, pickProgram }:
    [
      {
        inherit type;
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
        inherit type;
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
      #   inherit type;
      #   request = "attach";
      #   name = "Attach to gdbserver :1234";
      #   target = "localhost:1234";
      #   program = pickProgram;
      #   cwd = "\${workspaceFolder}";
      # }
    ];

  gdbConfigurations = mkGdbConfigurations {
    type = "gdb";
    pickProgram = mkPickProgram [ ];
  };

  rustConfigurations = mkGdbConfigurations {
    type = "rust-gdb";
    # Hide cargo build-script binaries (incl. cross-target dirs).
    pickProgram = mkPickProgram [
      "target/*/build"
      "target/*/*/build"
    ];
  };

  dap = action: "<cmd>lua require('dap').${action}()<cr>";
in
{
  plugins.dap = {
    enable = isLinux;

    # GDB >= 14 speaks the Debug Adapter Protocol natively.
    adapters.executables = lib.mkIf isLinux {
      # GDB >= 14 speaks the Debug Adapter Protocol natively.
      gdb = {
        command = lib.getExe pkgs.gdb;
        args = gdbArgs;
      };

      # Like gdb, but loads Rust's std pretty-printers (Vec, String, HashMap,
      # ...) from the project toolchain's sysroot, as `rust-gdb` does.
      # A function so the sysroot is resolved at launch, following the
      # devshell / rust-toolchain.toml.
      "rust-gdb".__raw = ''
        function(callback)
          local args = ${lib.nixvim.toLuaObject gdbArgs}
          if vim.fn.executable("rustc") == 1 then
            local res = vim.system({ "rustc", "--print", "sysroot" }, { text = true }):wait()
            local etc = vim.trim(res.stdout or "") .. "/lib/rustlib/etc"
            if res.code == 0 and vim.uv.fs_stat(etc) then
              vim.list_extend(args, {
                "-iex", "add-auto-load-safe-path " .. etc,
                "-iex", "dir " .. etc,
              })
            end
          end
          callback({ type = "executable", command = "${lib.getExe pkgs.gdb}", args = args })
        end
      '';
    };

    configurations = lib.mkIf isLinux {
      c = gdbConfigurations;
      cpp = gdbConfigurations;
      rust = rustConfigurations;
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
