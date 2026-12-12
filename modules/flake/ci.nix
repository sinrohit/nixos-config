# CI workflow definition using actions.nix
{
  inputs,
  self,
  lib,
  ...
}:
let
  supportedPlatforms = [
    "aarch64-linux"
    "aarch64-darwin"
    "x86_64-linux"
  ];

  mkHostInfo =
    kind: name: cfg:
    let
      platform = cfg.pkgs.stdenv.hostPlatform.system;
    in
    lib.optionalAttrs (lib.elem platform supportedPlatforms) {
      inherit name;
      hostPlatform = platform;
      attr =
        if kind == "nixos" then
          "nixosConfigurations.${name}.config.system.build.toplevel"
        else
          "darwinConfigurations.${name}.config.system.build.toplevel";
    };

  excludedHosts = [
    "enigma"
    "ema"
    "vaultwarden-vm"
    "trilium-vm"
    "ingress-vm"
    "pocketbase-vm"
  ];

  nixosHosts = lib.filter (h: h != { } && !(lib.elem h.name excludedHosts)) (
    lib.mapAttrsToList (mkHostInfo "nixos") (self.nixosConfigurations or { })
  );

  darwinHosts = lib.filter (h: h != { }) (
    lib.mapAttrsToList (mkHostInfo "darwin") (self.darwinConfigurations or { })
  );

  actions = {
    checkout = "actions/checkout@8e8c483db84b4bee98b60c0593521ed34d9990e8"; # v6.0.1
    update-flake-inputs = "mic92/update-flake-inputs@1e056167bd2101e587bd39deb2f64909b4759652"; # main
  };

  checkoutStep = {
    uses = actions.checkout;
    "with".persist-credentials = false;
  };
in
{
  imports = [ inputs.actions-nix.flakeModules.default ];

  flake.actions-nix = {
    pre-commit.enable = true;

    defaultValues.jobs = {
      timeout-minutes = 60;
      runs-on = "nixos-latest";
    };

    workflows = {
      ".github/workflows/ci.yaml" = {
        name = "ci";

        on = {
          push.branches = [ "main" ];
          pull_request = { };
          workflow_dispatch = { };
        };

        concurrency = {
          group = "ci-\${{ github.head_ref || github.ref_name }}";
          cancel-in-progress = "\${{ github.event_name == 'pull_request' }}";
        };

        permissions = { };

        jobs.eval = {
          name = "\${{ matrix.attrs.name }} (\${{ matrix.attrs.hostPlatform }})";
          strategy = {
            fail-fast = false;
            matrix.attrs = nixosHosts ++ darwinHosts;
          };
          runs-on = "nixos-latest";
          steps = [
            checkoutStep
            {
              name = "Run Nix CI 🔧";
              run = "nix eval git+file:.#\${{ matrix.attrs.attr }}";
            }
          ];
        };
      };

      ".github/workflows/update-inputs.yaml" = {
        name = "update-flake-inputs";

        on = {
          schedule = [ { cron = "0 2 * * 1"; } ];
          workflow_dispatch = { };
        };

        permissions = {
          contents = "write";
          pull-requests = "write";
        };

        jobs.update-inputs = {
          runs-on = "ubuntu-latest";

          steps = [
            (checkoutStep // { "with".token = "\${{ secrets.PAT }}"; })
            {
              name = "Update flake inputs";
              uses = actions.update-flake-inputs;
              "with" = {
                github-token = "\${{ secrets.PAT }}";
                auto-merge = false;
                commit-message = "chore(flake): update inputs";
                pr-title = "chore(flake): update inputs";
                pr-labels = "dependencies,nix";
              };
            }
          ];
        };
      };
    };
  };
}
