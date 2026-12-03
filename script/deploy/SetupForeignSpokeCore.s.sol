// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {
    AccessManagerUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/manager/AccessManagerUpgradeable.sol";
import {UpgradeableBeacon} from "@openzeppelin/contracts/proxy/beacon/UpgradeableBeacon.sol";

import {SetupForeignCore} from "./base/SetupForeignCore.s.sol";

import {ICoreRegistry} from "../../src/interfaces/ICoreRegistry.sol";
import {ISpokeCoreRegistry} from "../../src/interfaces/ISpokeCoreRegistry.sol";
import {OracleRegistry} from "../../src/registries/OracleRegistry.sol";
import {SpokeCoreFactory} from "../../src/factories/SpokeCoreFactory.sol";
import {SpokeCoreRegistry} from "../../src/registries/SpokeCoreRegistry.sol";
import {SwapModule} from "../../src/swap/SwapModule.sol";
import {TokenRegistry} from "../../src/registries/TokenRegistry.sol";

/// @notice Wires the spoke core deployed by `DeployForeignSpokeCore`, see `SetupForeignCore`.
contract SetupForeignSpokeCore is SetupForeignCore {
    function _buildCalls() internal override {
        BridgeData[] memory bridgesData = parseBridgesData(inputJson, ".bridgesTargets");
        SwapperData[] memory swappersData = parseSwappersData(inputJson, ".swappersTargets");
        SharedCore memory shared = _sharedCore(bridgesData);
        SpokeCore memory core = _deployedSpokeCore(shared);
        address registry = address(core.spokeCoreRegistry);

        // Registry wiring. OracleRegistry and TokenRegistry were set at initialization.
        _pushCall(
            "SpokeCoreRegistry.setCoreFactory",
            registry,
            abi.encodeCall(ICoreRegistry.setCoreFactory, (address(core.spokeCoreFactory)))
        );
        _pushCall(
            "SpokeCoreRegistry.setSwapModule",
            registry,
            abi.encodeCall(ICoreRegistry.setSwapModule, (address(core.swapModule)))
        );
        _pushCall(
            "SpokeCoreRegistry.setCaliberBeacon",
            registry,
            abi.encodeCall(ICoreRegistry.setCaliberBeacon, (address(core.caliberBeacon)))
        );
        _pushCall(
            "SpokeCoreRegistry.setCaliberMailboxBeacon",
            registry,
            abi.encodeCall(ISpokeCoreRegistry.setCaliberMailboxBeacon, (address(core.caliberMailboxBeacon)))
        );
        _pushBridgeCalls("SpokeCoreRegistry", registry, shared);
        _pushSwapperCalls(address(core.swapModule), swappersData);

        if (!skipAMSetup) {
            _pushAMSetup(
                shared.accessManager,
                _concat(
                    spokeCoreScopedAMFunctionRoles(core),
                    bridgeAdapterBeaconsAMFunctionRoles(bridgesData, _deployedBridgeAdapterBeacons(bridgesData))
                ),
                "SpokeCoreFactory",
                address(core.spokeCoreFactory)
            );
        }
    }

    function _recordDir() internal pure override returns (string memory) {
        return "spoke-cores";
    }

    function _loadFilenamesFromEnv() internal override {
        setFilenames(vm.envString("SPOKE_CORE_INPUT_FILENAME"), vm.envString("SPOKE_CORE_OUTPUT_FILENAME"));
    }

    /// @dev The spoke core of the output file, with the shared chain-scoped contracts.
    function _deployedSpokeCore(SharedCore memory shared) internal view returns (SpokeCore memory) {
        return SpokeCore({
            accessManager: AccessManagerUpgradeable(shared.accessManager),
            oracleRegistry: OracleRegistry(shared.oracleRegistry),
            swapModule: SwapModule(_deployed("SwapModule")),
            tokenRegistry: TokenRegistry(shared.tokenRegistry),
            spokeCoreRegistry: SpokeCoreRegistry(_deployed("SpokeCoreRegistry")),
            spokeCoreFactory: SpokeCoreFactory(_deployed("SpokeCoreFactory")),
            caliberBeacon: UpgradeableBeacon(_deployed("CaliberBeacon")),
            caliberMailboxBeacon: UpgradeableBeacon(_deployed("CaliberMailboxBeacon"))
        });
    }
}
