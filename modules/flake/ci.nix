# CI workflow definition using actions.nix
{
  inputs,
  self,
  lib,
  ...
}:
let
  hostAttrs =
    map (name: "nixosConfigurations.${name}.config.system.build.toplevel") (
      lib.attrNames (self.nixosConfigurations or { })
    )
    ++ map (name: "darwinConfigurations.${name}.config.system.build.toplevel") (
      lib.attrNames (self.darwinConfigurations or { })
    );

  evalScript = lib.concatMapStringsSep "\n" (
    attr: ''echo "=== Evaluating ${attr} ===" && nix eval git+file:.#${attr}.drvPath''
  ) hostAttrs;

  vmTests = [
    "router-test"
    "pocketbase-proxy-test"
    "monitoring-test"
  ];

  actions = {
    checkout = "actions/checkout@8e8c483db84b4bee98b60c0593521ed34d9990e8"; # v6.0.1
    nix-installer = "DeterminateSystems/nix-installer-action@c8249a3f7a40404c74628cf4686960563414c544";
    magic-nix-cache = "DeterminateSystems/magic-nix-cache-action@7a757cab7ee1211f45fdf169aa82f04b7296e697";
    create-pull-request = "peter-evans/create-pull-request@b7e12f4cd17744801df77793f3a957539f56fe2c";
  };

  checkoutStep = {
    uses = actions.checkout;
    "with".persist-credentials = false;
  };

  setupNixSteps = [
    { uses = actions.nix-installer; }
    { uses = actions.magic-nix-cache; }
  ];
in
{
  imports = [ inputs.actions-nix.flakeModules.default ];

  flake.actions-nix = {
    pre-commit.enable = true;

    defaultValues.jobs = {
      timeout-minutes = 60;
      runs-on = "ubuntu-latest";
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

        jobs = {
          eval = {
            name = "eval: all hosts";
            steps = [ checkoutStep ] ++ setupNixSteps ++ [
              {
                name = "Evaluate all Nix configurations";
                run = evalScript;
              }
            ];
          };

          vm-tests = {
            name = "vm-test: \${{ matrix.test }}";
            strategy = {
              fail-fast = false;
              matrix.test = vmTests;
            };
            steps = [
              checkoutStep
              {
                name = "Enable KVM for Nix sandbox";
                run = "if [ -e /dev/kvm ]; then sudo chmod 666 /dev/kvm; fi";
              }
            ]
            ++ setupNixSteps
            ++ [
              {
                name = "Run NixOS VM test";
                run = "nix build --print-build-logs git+file:.#checks.x86_64-linux.\${{ matrix.test }}";
              }
            ];
          };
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
          steps = [
            (checkoutStep // { "with".token = "\${{ secrets.PAT }}"; })
            { uses = actions.nix-installer; }
            {
              name = "Update all flake inputs";
              run = "nix flake update";
            }
            {
              name = "Create Pull Request";
              uses = actions.create-pull-request;
              "with" = {
                token = "\${{ secrets.PAT }}";
                branch = "chore/flake-update";
                delete-branch = true;
                commit-message = "chore(flake): update inputs";
                title = "chore(flake): update inputs";
                body = "Automated weekly `nix flake update` for all flake inputs.";
                labels = "dependencies,nix";
              };
            }
          ];
        };
      };
    };
  };
}
