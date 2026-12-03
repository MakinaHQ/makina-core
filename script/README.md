# Deploy Makina Core

This README outlines the steps to deploy the Makina Core contracts.

## Environment setup

- Copy `.env.example` to `.env` and fill in the required RPC URLs and the Etherscan API key.
- Build the project as described in the [root README](../README.md). `yarn build:ir` is required, as the scripts deploy `WeirollVM` from the IR build output.
- Some networks are preconfigured in `foundry.toml` and only require the corresponding environment variables. More networks can be added following similar configuration.
- Some chains are not supported by Etherscan and need a different verifier. For those, pass `--verifier <verifier>` to the commands below, plus `--verifier-url <api-url>` and `--etherscan-api-key <key>` if the verifier requires them, as forge does not read the verifier from `foundry.toml`.
- Notation used in the commands:
  - `<wallet-options>` - the flags specifying the deployer wallet, e.g. `--account <keystore-name>` for a Foundry keystore. For other options, refer to the [Foundry docs](https://getfoundry.sh/forge/reference/script/)
  - `<network-alias>` - must match a network name declared in `foundry.toml`
- Each script documents its env vars in its NatSpec header.

## Hub Chain Deployments

Set the `HUB_CORE_INPUT_FILENAME` and `HUB_CORE_OUTPUT_FILENAME` values in your `.env` file to define the input and output JSON filenames, respectively. For example, for a deployment on Ethereum Mainnet, both of these files can be named `Mainnet.json`.

### Shared contracts

1. Copy `script/deploy/inputs/hub-cores/TEMPLATE.json` to `script/deploy/inputs/hub-cores/{HUB_CORE_INPUT_FILENAME}` and fill in the required variables.
2. Run the following command to initiate the deployment. This will generate an output file at `script/deploy/outputs/hub-cores/{HUB_CORE_OUTPUT_FILENAME}` containing the deployed contract addresses.

```shell
forge script script/deploy/DeployHubCore.s.sol --rpc-url <network-alias> <wallet-options> --slow --broadcast --verify -vvvv
```

Note: This script performs deterministic deployment based on the deployer wallet address via the [CreateX Factory contract](https://github.com/pcaversaccio/createx). Implementation contracts already deployed by the same wallet are reused, and the script fails before broadcasting when a deterministic address is already occupied.

A deployment is either staging, where the deployer keeps sole control of the `AccessManager`, or production, where control is handed to the accounts configured in the input file.

#### Staging: skip the AccessManager setup

Set `SKIP_AM_SETUP=true` to skip the `AccessManager` setup (function roles and role grants). Every function stays restricted to the `ADMIN_ROLE`, which the deployer keeps to run the strategy instance scripts below directly. Leave unset (or `false`) for production.

#### Production: keep infra setup access

Set `KEEP_INFRA_SETUP_ACCESS=true` for the deployer to be able to run further setup without delay on the newly deployed `AccessManager`, despite the production access setup: it keeps the `ADMIN_ROLE` and is granted the `INFRA_CONFIG_ROLE` and the `INFRA_UPGRADE_ROLE`, with no execution delay. The input file still holds the final role grants only, so it must not grant any role to the deployer. Not compatible with `SKIP_AM_SETUP`.

Once the setup is done, on each chain, check that the super admin holds the `ADMIN_ROLE`, then renounce the deployer's roles:

```shell
cast call <access-manager> "hasRole(uint64,address)(bool,uint32)" 0 <super-admin> --rpc-url <network-alias>
for role in 1 6 0; do cast send <access-manager> "renounceRole(uint64,address)" $role <deployer> --rpc-url <network-alias> <wallet-options>; done
```

### Shared contracts of a foreign instance

An instance is one hub core plus the spoke cores reporting to it, identified by its hub chain id. A chain already hosting a core of the main instance can host the core of a second, foreign instance: the chain-scoped contracts (`AccessManager`, `OracleRegistry`, `TokenRegistry`, `WeirollVM` and the bridge configs) are shared, and only the instance-scoped contracts are deployed, at deterministic addresses discriminated by the foreign instance's hub chain id.

The shared contracts are read off the main instance's core registry on this chain, `mainCoreRegistry` in the input file. On the hub chain of a foreign instance, the main instance is a spoke, so that is its `SpokeCoreRegistry`.

Uses the same `HUB_CORE_INPUT_FILENAME` and `HUB_CORE_OUTPUT_FILENAME` variables as above.

1. Copy `script/deploy/inputs/hub-cores/Foreign-TEMPLATE.json` to `script/deploy/inputs/hub-cores/{HUB_CORE_INPUT_FILENAME}` and fill in the required variables.
2. Run the following command to initiate the deployment. This will generate an output file at `script/deploy/outputs/hub-cores/{HUB_CORE_OUTPUT_FILENAME}` containing the addresses of the contracts deployed by this script only.

```shell
forge script script/deploy/DeployForeignHubCore.s.sol --rpc-url <network-alias> <wallet-options> --slow --broadcast --verify -vvvv
```

3. Run the following command to log the calldata wiring the deployed contracts: the registry setters and swapper targets, then the `AccessManager` function roles and the `HubCoreFactory`'s `ADMIN_ROLE` grant. Every call is restricted to the `ADMIN_ROLE` of the shared `AccessManager`, and is logged alongside its `AccessManager.schedule` wrapper for roles with an execution delay, for the role holder to submit in this order.

```shell
VIEW_MODE=true forge script script/deploy/SetupForeignHubCore.s.sol --rpc-url <network-alias> -vvvv
```

Leave `VIEW_MODE` unset to broadcast the calls, from a wallet holding the `ADMIN_ROLE`. `SKIP_AM_SETUP=true` leaves out the `AccessManager` function roles and the `HubCoreFactory`'s `ADMIN_ROLE` grant, as for the main instance.

Strategy instances are then deployed with the scripts below, unchanged: they read the `HubCoreFactory` address from the output file.

### Strategy instances

In addition to `HUB_CORE_INPUT_FILENAME` and `HUB_CORE_OUTPUT_FILENAME` set above for shared contracts deployments, set the `HUB_STRAT_INPUT_FILENAME` and `HUB_STRAT_OUTPUT_FILENAME` values in your `.env` file.

The factory functions creating strategy instances are restricted to the `STRATEGY_DEPLOYMENT_ROLE`. The scripts below broadcast from the deployer wallet, or run in view mode for production.

#### Production: view mode

In production, strategy instances are created from an account holding the `STRATEGY_DEPLOYMENT_ROLE`. Set `VIEW_MODE=true` to log the call's target (the core factory) and calldata for that account to submit, alongside its `AccessManager.schedule` wrapper for roles with an execution delay, instead of broadcasting. No `<wallet-options>` are needed, and no output file is written (`HUB_STRAT_OUTPUT_FILENAME` can be left unset). The setting applies to all strategy instance scripts. Leave the variable unset (or `false`) to broadcast.

#### Hub Machine instance

1. Copy `script/deploy/inputs/hub-machines/TEMPLATE.json` to `script/deploy/inputs/hub-machines/{HUB_STRAT_INPUT_FILENAME}` and fill in the required variables.
2. Run the following command to initiate the deployment. This will generate an output file at `script/deploy/outputs/hub-machines/{HUB_STRAT_OUTPUT_FILENAME}`.

```shell
forge script script/deploy/DeployHubMachine.s.sol --rpc-url <network-alias> <wallet-options> --slow --broadcast --verify -vvvv
```

#### Pre-Deposit Vault instance

1. Copy `script/deploy/inputs/pre-deposit-vaults/TEMPLATE.json` to `script/deploy/inputs/pre-deposit-vaults/{HUB_STRAT_INPUT_FILENAME}` and fill in the required variables.
2. Run the following command to initiate the deployment. This will generate an output file at `script/deploy/outputs/pre-deposit-vaults/{HUB_STRAT_OUTPUT_FILENAME}`.

```shell
forge script script/deploy/DeployPreDepositVault.s.sol --rpc-url <network-alias> <wallet-options> --slow --broadcast --verify -vvvv
```

#### Pre-Deposit Vault instance migration into Hub Machine instance

1. Copy `script/deploy/inputs/pre-deposit-migrations/TEMPLATE.json` to `script/deploy/inputs/pre-deposit-migrations/{HUB_STRAT_INPUT_FILENAME}` and fill in the required variables.
2. Run the following command to initiate the deployment. This will generate an output file at `script/deploy/outputs/pre-deposit-migrations/{HUB_STRAT_OUTPUT_FILENAME}`.

```shell
forge script script/deploy/DeployHubMachineFromPreDeposit.s.sol --rpc-url <network-alias> <wallet-options> --slow --broadcast --verify -vvvv
```

## Spoke Chain Deployments

Set the `SPOKE_CORE_INPUT_FILENAME` and `SPOKE_CORE_OUTPUT_FILENAME` values in your `.env` file to define the input and output JSON filenames, respectively. For example, for a deployment on Base Mainnet, both of these files can be named `Base.json`.

### Shared contracts

1. Copy `script/deploy/inputs/spoke-cores/TEMPLATE.json` to `script/deploy/inputs/spoke-cores/{SPOKE_CORE_INPUT_FILENAME}` and fill in the required variables.
2. Run the following command to initiate the deployment. This will generate an output file at `script/deploy/outputs/spoke-cores/{SPOKE_CORE_OUTPUT_FILENAME}`.

```shell
forge script script/deploy/DeploySpokeCore.s.sol --rpc-url <network-alias> <wallet-options> --slow --broadcast --verify -vvvv
```

Note: Same as for hub chain shared contracts deployment, this script performs deterministic deployment based on the deployer wallet address via the [CreateX Factory contract](https://github.com/pcaversaccio/createx). The `SKIP_AM_SETUP` and `KEEP_INFRA_SETUP_ACCESS` settings apply as described for the hub chain.

### Shared contracts of a foreign instance

Same as for the hub chain, with the spoke-side scripts and template. The input file names the foreign instance's `hubChainId`, and `mainCoreRegistry` is the main instance's core registry on this chain, hub or spoke depending on its role there. Uses the same `SPOKE_CORE_INPUT_FILENAME` and `SPOKE_CORE_OUTPUT_FILENAME` variables as above.

1. Copy `script/deploy/inputs/spoke-cores/Foreign-TEMPLATE.json` to `script/deploy/inputs/spoke-cores/{SPOKE_CORE_INPUT_FILENAME}` and fill in the required variables.
2. Run the following command to initiate the deployment. This will generate an output file at `script/deploy/outputs/spoke-cores/{SPOKE_CORE_OUTPUT_FILENAME}` containing the addresses of the contracts deployed by this script only.

```shell
forge script script/deploy/DeployForeignSpokeCore.s.sol --rpc-url <network-alias> <wallet-options> --slow --broadcast --verify -vvvv
```

3. Run the following command to log the calldata wiring the deployed contracts, as described for the hub chain.

```shell
VIEW_MODE=true forge script script/deploy/SetupForeignSpokeCore.s.sol --rpc-url <network-alias> -vvvv
```

### Strategy instances

In addition to `SPOKE_CORE_INPUT_FILENAME` and `SPOKE_CORE_OUTPUT_FILENAME` set above for shared contracts deployments, set the `SPOKE_STRAT_INPUT_FILENAME` and `SPOKE_STRAT_OUTPUT_FILENAME` values in your `.env` file. The `VIEW_MODE` setting applies as described for the hub chain.

#### Spoke Caliber instance

1. Copy `script/deploy/inputs/spoke-calibers/TEMPLATE.json` to `script/deploy/inputs/spoke-calibers/{SPOKE_STRAT_INPUT_FILENAME}` and fill in the required variables.
2. Run the following command to initiate the deployment. This will generate an output file at `script/deploy/outputs/spoke-calibers/{SPOKE_STRAT_OUTPUT_FILENAME}`.

```shell
forge script script/deploy/DeploySpokeCaliber.s.sol --rpc-url <network-alias> <wallet-options> --slow --broadcast --verify -vvvv
```

## Timelock Controller Deployment

Set the `TIMELOCK_CONTROLLER_INPUT_FILENAME` and `TIMELOCK_CONTROLLER_OUTPUT_FILENAME` values in your `.env` file to define the input and output JSON filenames, respectively. For example, for a deployment on Ethereum Mainnet, both of these files can be named `Mainnet.json`.

1. Copy `script/deploy/inputs/timelock-controllers/TEMPLATE.json` to `script/deploy/inputs/timelock-controllers/{TIMELOCK_CONTROLLER_INPUT_FILENAME}` and fill in the required variables.
2. Run the following command to initiate the deployment. This will generate an output file at `script/deploy/outputs/timelock-controllers/{TIMELOCK_CONTROLLER_OUTPUT_FILENAME}`.

```shell
forge script script/deploy/DeployTimelockController.s.sol --rpc-url <network-alias> <wallet-options> --slow --broadcast --verify -vvvv
```

Some strategy risk functions are intended to be restricted to an external timelock contract. This repo provides a script to deploy an OpenZeppelin's [`TimelockController`](https://github.com/OpenZeppelin/openzeppelin-contracts/blob/master/contracts/governance/TimelockController.sol) contract, prior to strategy deployment.
