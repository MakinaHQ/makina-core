// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {
    AccessManagerUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/manager/AccessManagerUpgradeable.sol";
import {UpgradeableBeacon} from "@openzeppelin/contracts/proxy/beacon/UpgradeableBeacon.sol";

import {SetupForeignCore} from "./base/SetupForeignCore.s.sol";

import {HubCoreFactory} from "../../src/factories/HubCoreFactory.sol";
import {HubCoreRegistry} from "../../src/registries/HubCoreRegistry.sol";
import {ICoreRegistry} from "../../src/interfaces/ICoreRegistry.sol";
import {IHubCoreRegistry} from "../../src/interfaces/IHubCoreRegistry.sol";
import {OracleRegistry} from "../../src/registries/OracleRegistry.sol";
import {SwapModule} from "../../src/swap/SwapModule.sol";
import {TokenRegistry} from "../../src/registries/TokenRegistry.sol";

/// @notice Wires the hub core deployed by `DeployForeignHubCore`, see `SetupForeignCore`.
contract SetupForeignHubCore is SetupForeignCore {
    function _buildCalls() internal override {
        BridgeData[] memory bridgesData = parseBridgesData(inputJson, ".bridgesTargets");
        SwapperData[] memory swappersData = parseSwappersData(inputJson, ".swappersTargets");
        SharedCore memory shared = _sharedCore(bridgesData);
        HubCore memory core = _deployedHubCore(shared);
        address registry = address(core.hubCoreRegistry);

        // Registry wiring. OracleRegistry and TokenRegistry were set at initialization.
        _pushCall(
            "HubCoreRegistry.setCoreFactory",
            registry,
            abi.encodeCall(ICoreRegistry.setCoreFactory, (address(core.hubCoreFactory)))
        );
        _pushCall(
            "HubCoreRegistry.setSwapModule",
            registry,
            abi.encodeCall(ICoreRegistry.setSwapModule, (address(core.swapModule)))
        );
        _pushCall(
            "HubCoreRegistry.setCaliberBeacon",
            registry,
            abi.encodeCall(ICoreRegistry.setCaliberBeacon, (address(core.caliberBeacon)))
        );
        _pushCall(
            "HubCoreRegistry.setMachineBeacon",
            registry,
            abi.encodeCall(IHubCoreRegistry.setMachineBeacon, (address(core.machineBeacon)))
        );
        _pushCall(
            "HubCoreRegistry.setPreDepositVaultBeacon",
            registry,
            abi.encodeCall(IHubCoreRegistry.setPreDepositVaultBeacon, (address(core.preDepositVaultBeacon)))
        );
        _pushBridgeCalls("HubCoreRegistry", registry, shared);
        _pushSwapperCalls(address(core.swapModule), swappersData);

        if (!skipAMSetup) {
            _pushAMSetup(
                shared.accessManager,
                _concat(
                    hubCoreScopedAMFunctionRoles(core),
                    bridgeAdapterBeaconsAMFunctionRoles(bridgesData, _deployedBridgeAdapterBeacons(bridgesData))
                ),
                "HubCoreFactory",
                address(core.hubCoreFactory)
            );
        }
    }

    function _recordDir() internal pure override returns (string memory) {
        return "hub-cores";
    }

    function _loadFilenamesFromEnv() internal override {
        setFilenames(vm.envString("HUB_CORE_INPUT_FILENAME"), vm.envString("HUB_CORE_OUTPUT_FILENAME"));
    }

    /// @dev The hub core of the output file, with the shared chain-scoped contracts.
    function _deployedHubCore(SharedCore memory shared) internal view returns (HubCore memory) {
        return HubCore({
            accessManager: AccessManagerUpgradeable(shared.accessManager),
            oracleRegistry: OracleRegistry(shared.oracleRegistry),
            swapModule: SwapModule(_deployed("SwapModule")),
            tokenRegistry: TokenRegistry(shared.tokenRegistry),
            hubCoreRegistry: HubCoreRegistry(_deployed("HubCoreRegistry")),
            hubCoreFactory: HubCoreFactory(_deployed("HubCoreFactory")),
            caliberBeacon: UpgradeableBeacon(_deployed("CaliberBeacon")),
            machineBeacon: UpgradeableBeacon(_deployed("MachineBeacon")),
            preDepositVaultBeacon: UpgradeableBeacon(_deployed("PreDepositVaultBeacon"))
        });
    }
}
