// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";
import {IAccessManager} from "@openzeppelin/contracts/access/manager/IAccessManager.sol";
import {
    AccessManagerUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/manager/AccessManagerUpgradeable.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";
import {TransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {UpgradeableBeacon} from "@openzeppelin/contracts/proxy/beacon/UpgradeableBeacon.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

import {AcrossV3BridgeAdapter} from "../../src/bridge/adapters/AcrossV3BridgeAdapter.sol";
import {AcrossV3BridgeConfig} from "../../src/bridge/configs/AcrossV3BridgeConfig.sol";
import {Caliber} from "../../src/caliber/Caliber.sol";
import {CctpV2BridgeAdapter} from "../../src/bridge/adapters/CctpV2BridgeAdapter.sol";
import {CctpV2BridgeConfig} from "../../src/bridge/configs/CctpV2BridgeConfig.sol";
import {SpokeCoreFactory} from "../../src/factories/SpokeCoreFactory.sol";
import {CaliberMailbox} from "../../src/caliber/CaliberMailbox.sol";
import {HubCoreRegistry} from "../../src/registries/HubCoreRegistry.sol";
import {IAcrossV3BridgeConfig} from "../../src/interfaces/IAcrossV3BridgeConfig.sol";
import {IBridgeAdapterFactory} from "../../src/interfaces/IBridgeAdapterFactory.sol";
import {ICaliber} from "../../src/interfaces/ICaliber.sol";
import {ICctpV2BridgeConfig} from "../../src/interfaces/ICctpV2BridgeConfig.sol";
import {ICoreRegistry} from "../../src/interfaces/ICoreRegistry.sol";
import {IHubCoreFactory} from "../../src/interfaces/IHubCoreFactory.sol";
import {IHubCoreRegistry} from "../../src/interfaces/IHubCoreRegistry.sol";
import {ILayerZeroV2BridgeConfig} from "../../src/interfaces/ILayerZeroV2BridgeConfig.sol";
import {IOracleRegistry} from "../../src/interfaces/IOracleRegistry.sol";
import {IRCodeReader} from "../utils/IRCodeReader.sol";
import {ISpokeCoreFactory} from "../../src/interfaces/ISpokeCoreFactory.sol";
import {ISpokeCoreRegistry} from "../../src/interfaces/ISpokeCoreRegistry.sol";
import {ISwapModule} from "../../src/interfaces/ISwapModule.sol";
import {ITokenRegistry} from "../../src/interfaces/ITokenRegistry.sol";
import {IntegrationIds} from "../utils/IntegrationIds.sol";
import {JsonParser} from "../utils/JsonParser.sol";
import {LayerZeroV2BridgeAdapter} from "../../src/bridge/adapters/LayerZeroV2BridgeAdapter.sol";
import {LayerZeroV2BridgeConfig} from "../../src/bridge/configs/LayerZeroV2BridgeConfig.sol";
import {Machine} from "../../src/machine/Machine.sol";
import {HubCoreFactory} from "../../src/factories/HubCoreFactory.sol";
import {OracleRegistry} from "../../src/registries/OracleRegistry.sol";
import {PreDepositVault} from "../../src/pre-deposit/PreDepositVault.sol";
import {ProxyUtils} from "../utils/ProxyUtils.sol";
import {Roles} from "../../src/libraries/Roles.sol";
import {SaltDomains} from "../utils/SaltDomains.sol";
import {SpokeCoreRegistry} from "../../src/registries/SpokeCoreRegistry.sol";
import {SwapModule} from "../../src/swap/SwapModule.sol";
import {TokenRegistry} from "../../src/registries/TokenRegistry.sol";

abstract contract Base is IRCodeReader, ProxyUtils, JsonParser, SaltDomains, IntegrationIds {
    struct HubCore {
        AccessManagerUpgradeable accessManager;
        OracleRegistry oracleRegistry;
        SwapModule swapModule;
        TokenRegistry tokenRegistry;
        HubCoreRegistry hubCoreRegistry;
        HubCoreFactory hubCoreFactory;
        UpgradeableBeacon caliberBeacon;
        UpgradeableBeacon machineBeacon;
        UpgradeableBeacon preDepositVaultBeacon;
    }

    struct SpokeCore {
        AccessManagerUpgradeable accessManager;
        OracleRegistry oracleRegistry;
        SwapModule swapModule;
        TokenRegistry tokenRegistry;
        SpokeCoreRegistry spokeCoreRegistry;
        SpokeCoreFactory spokeCoreFactory;
        UpgradeableBeacon caliberBeacon;
        UpgradeableBeacon caliberMailboxBeacon;
    }

    /// @dev A `setTargetFunctionRole` assignment, `targetName` labelling it in logs.
    struct AMFunctionRole {
        string targetName;
        address target;
        bytes4[] selectors;
        uint64 roleId;
    }

    /// @dev Chain-scoped components, shared with a foreign instance.
    struct SharedCore {
        address accessManager;
        address oracleRegistry;
        address tokenRegistry;
        address weirollVM;
        uint16[] bridgeIds;
        address[] bridgeConfigs;
    }

    /// @dev Hub chain id of the instance being deployed, zero for the main instance. See `_instanceSalt`.
    uint256 internal _instanceId;

    ///
    /// CORE DEPLOYMENTS
    ///

    function deployHubCore(address initialAMAdmin, address creForwarder) internal returns (HubCore memory deployment) {
        _instanceId = 0;

        // Access Manager
        deployment.accessManager = _deployAccessManager(initialAMAdmin, initialAMAdmin);

        // Oracle Registry
        deployment.oracleRegistry =
            _deployOracleRegistry(address(deployment.accessManager), address(deployment.accessManager));

        // Token Registry
        deployment.tokenRegistry =
            _deployTokenRegistry(address(deployment.accessManager), address(deployment.accessManager));

        // Hub Core Registry
        deployment.hubCoreRegistry = _deployHubCoreRegistry(
            address(deployment.accessManager),
            address(deployment.oracleRegistry),
            address(deployment.tokenRegistry),
            address(deployment.accessManager)
        );

        // Hub Core Factory
        deployment.hubCoreFactory = _deployHubCoreFactory(
            address(deployment.accessManager), address(deployment.hubCoreRegistry), address(deployment.accessManager)
        );

        // Swap Module
        deployment.swapModule = _deploySwapModule(
            address(deployment.accessManager), address(deployment.hubCoreRegistry), address(deployment.accessManager)
        );

        // Weiroll VM
        address weirollVM = _deployWeirollVM();

        // Caliber Beacon
        deployment.caliberBeacon =
            _deployCaliberBeacon(address(deployment.accessManager), address(deployment.hubCoreRegistry), weirollVM);

        // Machine Beacon
        deployment.machineBeacon =
            _deployMachineBeacon(address(deployment.accessManager), address(deployment.hubCoreRegistry), creForwarder);

        // PreDeposit Vault Beacon
        deployment.preDepositVaultBeacon =
            _deployPreDepositVaultBeacon(address(deployment.accessManager), address(deployment.hubCoreRegistry));
    }

    function deploySpokeCore(address initialAMAdmin, uint256 hubChainId)
        internal
        returns (SpokeCore memory deployment)
    {
        _instanceId = 0;

        // Access Manager
        deployment.accessManager = _deployAccessManager(initialAMAdmin, initialAMAdmin);

        // Oracle Registry
        deployment.oracleRegistry =
            _deployOracleRegistry(address(deployment.accessManager), address(deployment.accessManager));

        // Token Registry
        deployment.tokenRegistry =
            _deployTokenRegistry(address(deployment.accessManager), address(deployment.accessManager));

        // Spoke Core Registry
        deployment.spokeCoreRegistry = _deploySpokeCoreRegistry(
            address(deployment.accessManager),
            address(deployment.oracleRegistry),
            address(deployment.tokenRegistry),
            address(deployment.accessManager)
        );

        // Spoke Core Factory
        deployment.spokeCoreFactory = _deploySpokeCoreFactory(
            address(deployment.accessManager), address(deployment.spokeCoreRegistry), address(deployment.accessManager)
        );

        // Swap Module
        deployment.swapModule = _deploySwapModule(
            address(deployment.accessManager), address(deployment.spokeCoreRegistry), address(deployment.accessManager)
        );

        // Weiroll VM
        address weirollVM = _deployWeirollVM();

        // Caliber Beacon
        deployment.caliberBeacon =
            _deployCaliberBeacon(address(deployment.accessManager), address(deployment.spokeCoreRegistry), weirollVM);

        // Caliber Mailbox Beacon
        deployment.caliberMailboxBeacon = _deployCaliberMailboxBeacon(
            address(deployment.accessManager), address(deployment.spokeCoreRegistry), hubChainId
        );
    }

    /// @dev Hub core of a foreign instance: the instance-scoped components only, at this chain id's salt domains,
    ///      owned by the shared AccessManager. No bridges, see `deployBridgeAdapterBeacons`, and no setup.
    function deployForeignHubCore(SharedCore memory shared, address creForwarder)
        internal
        returns (HubCore memory deployment)
    {
        _instanceId = block.chainid;

        // Shared chain-scoped components
        deployment.accessManager = AccessManagerUpgradeable(shared.accessManager);
        deployment.oracleRegistry = OracleRegistry(shared.oracleRegistry);
        deployment.tokenRegistry = TokenRegistry(shared.tokenRegistry);

        // Hub Core Registry
        deployment.hubCoreRegistry = _deployHubCoreRegistry(
            shared.accessManager, shared.oracleRegistry, shared.tokenRegistry, shared.accessManager
        );

        // Hub Core Factory
        deployment.hubCoreFactory =
            _deployHubCoreFactory(shared.accessManager, address(deployment.hubCoreRegistry), shared.accessManager);

        // Swap Module
        deployment.swapModule =
            _deploySwapModule(shared.accessManager, address(deployment.hubCoreRegistry), shared.accessManager);

        // Caliber Beacon
        deployment.caliberBeacon =
            _deployCaliberBeacon(shared.accessManager, address(deployment.hubCoreRegistry), shared.weirollVM);

        // Machine Beacon
        deployment.machineBeacon =
            _deployMachineBeacon(shared.accessManager, address(deployment.hubCoreRegistry), creForwarder);

        // PreDeposit Vault Beacon
        deployment.preDepositVaultBeacon =
            _deployPreDepositVaultBeacon(shared.accessManager, address(deployment.hubCoreRegistry));
    }

    /// @dev Bridge configs are read for `bridgesData` only.
    function readSharedCore(address mainRegistry, BridgeData[] memory bridgesData)
        internal
        view
        returns (SharedCore memory shared)
    {
        require(mainRegistry.code.length != 0, "Base: no code at main registry");

        shared.accessManager = IAccessManaged(mainRegistry).authority();
        shared.oracleRegistry = ICoreRegistry(mainRegistry).oracleRegistry();
        shared.tokenRegistry = ICoreRegistry(mainRegistry).tokenRegistry();
        require(shared.oracleRegistry != address(0), "Base: main OracleRegistry not set");
        require(shared.tokenRegistry != address(0), "Base: main TokenRegistry not set");

        address caliberBeacon = ICoreRegistry(mainRegistry).caliberBeacon();
        require(caliberBeacon != address(0), "Base: main CaliberBeacon not set");
        shared.weirollVM = ICaliber(UpgradeableBeacon(caliberBeacon).implementation()).weirollVm();

        shared.bridgeIds = new uint16[](bridgesData.length);
        shared.bridgeConfigs = new address[](bridgesData.length);
        for (uint256 i; i < bridgesData.length; ++i) {
            uint16 bridgeId = bridgesData[i].bridgeId;
            address bridgeConfig = ICoreRegistry(mainRegistry).bridgeConfig(bridgeId);
            require(bridgeConfig != address(0), "Base: main BridgeConfig not set");
            shared.bridgeIds[i] = bridgeId;
            shared.bridgeConfigs[i] = bridgeConfig;
        }
    }

    /// @dev Spoke core of a foreign instance, see `deployForeignHubCore`.
    function deployForeignSpokeCore(SharedCore memory shared, uint256 hubChainId)
        internal
        returns (SpokeCore memory deployment)
    {
        _instanceId = hubChainId;

        // Shared chain-scoped components
        deployment.accessManager = AccessManagerUpgradeable(shared.accessManager);
        deployment.oracleRegistry = OracleRegistry(shared.oracleRegistry);
        deployment.tokenRegistry = TokenRegistry(shared.tokenRegistry);

        // Spoke Core Registry
        deployment.spokeCoreRegistry = _deploySpokeCoreRegistry(
            shared.accessManager, shared.oracleRegistry, shared.tokenRegistry, shared.accessManager
        );

        // Spoke Core Factory
        deployment.spokeCoreFactory =
            _deploySpokeCoreFactory(shared.accessManager, address(deployment.spokeCoreRegistry), shared.accessManager);

        // Swap Module
        deployment.swapModule =
            _deploySwapModule(shared.accessManager, address(deployment.spokeCoreRegistry), shared.accessManager);

        // Caliber Beacon
        deployment.caliberBeacon =
            _deployCaliberBeacon(shared.accessManager, address(deployment.spokeCoreRegistry), shared.weirollVM);

        // Caliber Mailbox Beacon
        deployment.caliberMailboxBeacon =
            _deployCaliberMailboxBeacon(shared.accessManager, address(deployment.spokeCoreRegistry), hubChainId);
    }

    /// @dev Bridge configs only, chain-scoped, in the order of `bridgesData`.
    function deployBridgeConfigs(address accessManager, BridgeData[] memory bridgesData)
        internal
        returns (TransparentUpgradeableProxy[] memory bridgeConfigs)
    {
        bridgeConfigs = new TransparentUpgradeableProxy[](bridgesData.length);
        for (uint256 i; i < bridgesData.length; ++i) {
            uint16 bridgeId = bridgesData[i].bridgeId;
            address bridgeConfig;
            if (bridgeId == ACROSS_V3_BRIDGE_ID) {
                bridgeConfig = address(_deployAcrossV3BridgeConfig(accessManager, accessManager));
            } else if (bridgeId == LAYER_ZERO_V2_BRIDGE_ID) {
                bridgeConfig = address(_deployLayerZeroV2BridgeConfig(accessManager, accessManager));
            } else if (bridgeId == CCTP_V2_BRIDGE_ID) {
                bridgeConfig = address(_deployCctpV2BridgeConfig(accessManager, accessManager));
            } else {
                revert("Bridge not supported");
            }
            bridgeConfigs[i] = TransparentUpgradeableProxy(payable(bridgeConfig));
        }
    }

    /// @dev Bridge adapter beacons only, instance-scoped, in the order of `bridgesData`. Deployed at the salt domains
    ///      of the instance of the core deployed last, see `_instanceId`.
    function deployBridgeAdapterBeacons(address beaconOwner, address coreRegistry, BridgeData[] memory bridgesData)
        internal
        returns (UpgradeableBeacon[] memory bridgeAdapterBeacons)
    {
        bridgeAdapterBeacons = new UpgradeableBeacon[](bridgesData.length);
        for (uint256 i; i < bridgesData.length; ++i) {
            uint16 bridgeId = bridgesData[i].bridgeId;
            if (bridgeId == ACROSS_V3_BRIDGE_ID) {
                bridgeAdapterBeacons[i] =
                    _deployAcrossV3BridgeAdapterBeacon(beaconOwner, coreRegistry, bridgesData[i].executionTarget);
            } else if (bridgeId == LAYER_ZERO_V2_BRIDGE_ID) {
                bridgeAdapterBeacons[i] =
                    _deployLayerZeroV2BridgeAdapterBeacon(beaconOwner, coreRegistry, bridgesData[i].receiveSource);
            } else if (bridgeId == CCTP_V2_BRIDGE_ID) {
                bridgeAdapterBeacons[i] = _deployCctpV2BridgeAdapterBeacon(
                    beaconOwner, coreRegistry, bridgesData[i].executionTarget, bridgesData[i].receiveSource
                );
            } else {
                revert("Bridge not supported");
            }
        }
    }

    ///
    /// REGISTRIES SETUP
    ///

    function setupHubCoreRegistry(HubCore memory deployment) internal {
        deployment.hubCoreRegistry.setOracleRegistry(address(deployment.oracleRegistry));
        deployment.hubCoreRegistry.setSwapModule(address(deployment.swapModule));
        deployment.hubCoreRegistry.setTokenRegistry(address(deployment.tokenRegistry));
        deployment.hubCoreRegistry.setCoreFactory(address(deployment.hubCoreFactory));
        deployment.hubCoreRegistry.setCaliberBeacon(address(deployment.caliberBeacon));
        deployment.hubCoreRegistry.setMachineBeacon(address(deployment.machineBeacon));
        deployment.hubCoreRegistry.setPreDepositVaultBeacon(address(deployment.preDepositVaultBeacon));
    }

    function setupSpokeCoreRegistry(SpokeCore memory deployment) internal {
        deployment.spokeCoreRegistry.setOracleRegistry(address(deployment.oracleRegistry));
        deployment.spokeCoreRegistry.setSwapModule(address(deployment.swapModule));
        deployment.spokeCoreRegistry.setTokenRegistry(address(deployment.tokenRegistry));
        deployment.spokeCoreRegistry.setCoreFactory(address(deployment.spokeCoreFactory));
        deployment.spokeCoreRegistry.setCaliberBeacon(address(deployment.caliberBeacon));
        deployment.spokeCoreRegistry.setCaliberMailboxBeacon(address(deployment.caliberMailboxBeacon));
    }

    function setupOracleRegistry(OracleRegistry oracleRegistry, PriceFeedRoute[] memory priceFeedRoutes) internal {
        for (uint256 i; i < priceFeedRoutes.length; ++i) {
            oracleRegistry.setFeedRoute(
                priceFeedRoutes[i].token,
                priceFeedRoutes[i].feed1,
                priceFeedRoutes[i].stalenessThreshold1,
                priceFeedRoutes[i].feed2,
                priceFeedRoutes[i].stalenessThreshold2
            );
        }
    }

    function setupTokenRegistry(TokenRegistry tokenRegistry, TokenToRegister[] memory tokensToRegister) internal {
        for (uint256 i; i < tokensToRegister.length; ++i) {
            tokenRegistry.setToken(
                tokensToRegister[i].localToken, tokensToRegister[i].foreignEvmChainId, tokensToRegister[i].foreignToken
            );
        }
    }

    /// @dev Registers the bridge configs and adapter beacons in `coreRegistry`, in the order of `bridgesData`.
    function setupCoreRegistryBridges(
        ICoreRegistry coreRegistry,
        BridgeData[] memory bridgesData,
        TransparentUpgradeableProxy[] memory bridgeConfigs,
        UpgradeableBeacon[] memory bridgeAdapterBeacons
    ) internal {
        for (uint256 i; i < bridgesData.length; ++i) {
            coreRegistry.setBridgeConfig(bridgesData[i].bridgeId, address(bridgeConfigs[i]));
            coreRegistry.setBridgeAdapterBeacon(bridgesData[i].bridgeId, address(bridgeAdapterBeacons[i]));
        }
    }

    ///
    /// SWAPMODULE SETUP
    ///

    function setupSwapModule(SwapModule swapModule, SwapperData[] memory swappersData) internal {
        for (uint256 i; i < swappersData.length; ++i) {
            swapModule.setSwapperTargets(
                swappersData[i].swapperId, swappersData[i].approvalTarget, swappersData[i].executionTarget
            );
        }
    }

    ///
    /// ACCESS MANAGER SETUP
    ///

    function transferAccessManagerOwnership(AccessManagerUpgradeable accessManager) internal {
        Ownable(getProxyAdmin(address(accessManager))).transferOwnership(address(accessManager));
    }

    function setupAccessManagerRoles(
        AccessManagerUpgradeable accessManager,
        AMRoleGrant memory superAdminRoleGrant,
        AMRoleGrant[] memory otherRoleGrants,
        address coreFactory,
        address deployer,
        bool keepInfraSetupAccess
    ) internal {
        accessManager.multicall(
            _accessManagerRolesCalls(
                accessManager, superAdminRoleGrant, otherRoleGrants, coreFactory, deployer, keepInfraSetupAccess
            )
        );
    }

    function setupHubCoreAMFunctionRoles(HubCore memory deployment) internal {
        deployment.accessManager.multicall(_setTargetFunctionRoleCalls(hubCoreAMFunctionRoles(deployment)));
    }

    function setupSpokeCoreAMFunctionRoles(SpokeCore memory deployment) internal {
        deployment.accessManager.multicall(_setTargetFunctionRoleCalls(spokeCoreAMFunctionRoles(deployment)));
    }

    /// @dev AccessManager calls granting the super admin role, the core factory's ADMIN_ROLE and the other roles, and
    ///      setting GUARDIAN_ROLE as guardian of the non-admin roles. Then the deployer:
    ///      - with `keepInfraSetupAccess`, keeps its ADMIN_ROLE and is granted INFRA_CONFIG_ROLE and INFRA_UPGRADE_ROLE
    ///        with no delay, for further setup. The role grants must then exclude it.
    ///      - otherwise, loses its ADMIN_ROLE, unless it is the super admin.
    function _accessManagerRolesCalls(
        AccessManagerUpgradeable accessManager,
        AMRoleGrant memory superAdminRoleGrant,
        AMRoleGrant[] memory otherRoleGrants,
        address coreFactory,
        address deployer,
        bool keepInfraSetupAccess
    ) internal view returns (bytes[] memory calls) {
        if (keepInfraSetupAccess) {
            require(superAdminRoleGrant.account != deployer, "Base: deployer in role grants");
            for (uint256 i; i < otherRoleGrants.length; ++i) {
                require(otherRoleGrants[i].account != deployer, "Base: deployer in role grants");
            }
        }

        uint64 adminRole = accessManager.ADMIN_ROLE();
        uint64[6] memory guardedRoles = [
            Roles.INFRA_CONFIG_ROLE,
            Roles.STRATEGY_DEPLOYMENT_ROLE,
            Roles.STRATEGY_COMPONENTS_LINKING_ROLE,
            Roles.STRATEGY_MANAGEMENT_CONFIG_ROLE,
            Roles.STRATEGY_FEE_CONFIG_ROLE,
            Roles.INFRA_UPGRADE_ROLE
        ];
        bool revokeDeployer = !keepInfraSetupAccess && deployer != superAdminRoleGrant.account;

        calls = new bytes[](
            2 + otherRoleGrants.length + guardedRoles.length + (keepInfraSetupAccess ? 2 : 0) + (revokeDeployer ? 1 : 0)
        );
        uint256 n;

        // Grant super admin role
        calls[n++] = _grantRoleCall(superAdminRoleGrant);
        calls[n++] = abi.encodeCall(IAccessManager.grantRole, (adminRole, coreFactory, 0));

        // Grant other roles
        for (uint256 i; i < otherRoleGrants.length; ++i) {
            calls[n++] = _grantRoleCall(otherRoleGrants[i]);
        }

        // Set GUARDIAN_ROLE as guardian of the non-admin roles
        for (uint256 i; i < guardedRoles.length; ++i) {
            calls[n++] = abi.encodeCall(IAccessManager.setRoleGuardian, (guardedRoles[i], Roles.GUARDIAN_ROLE));
        }

        if (keepInfraSetupAccess) {
            calls[n++] = abi.encodeCall(IAccessManager.grantRole, (Roles.INFRA_CONFIG_ROLE, deployer, 0));
            calls[n++] = abi.encodeCall(IAccessManager.grantRole, (Roles.INFRA_UPGRADE_ROLE, deployer, 0));
        }

        if (revokeDeployer) {
            calls[n++] = abi.encodeCall(IAccessManager.revokeRole, (adminRole, deployer));
        }
    }

    ///
    /// ACCESS MANAGER FUNCTION ROLES
    ///

    function hubCoreAMFunctionRoles(HubCore memory deployment) internal view returns (AMFunctionRole[] memory) {
        return _concat(
            sharedCoreAMFunctionRoles(
                address(deployment.accessManager), address(deployment.oracleRegistry), address(deployment.tokenRegistry)
            ),
            hubCoreScopedAMFunctionRoles(deployment)
        );
    }

    function spokeCoreAMFunctionRoles(SpokeCore memory deployment) internal view returns (AMFunctionRole[] memory) {
        return _concat(
            sharedCoreAMFunctionRoles(
                address(deployment.accessManager), address(deployment.oracleRegistry), address(deployment.tokenRegistry)
            ),
            spokeCoreScopedAMFunctionRoles(deployment)
        );
    }

    /// @dev The function roles of the chain-scoped contracts, bridge configs aside: the AccessManager's ProxyAdmin, the
    ///      OracleRegistry and the TokenRegistry.
    function sharedCoreAMFunctionRoles(address accessManager, address oracleRegistry, address tokenRegistry)
        internal
        view
        returns (AMFunctionRole[] memory functionRoles)
    {
        functionRoles = new AMFunctionRole[](5);

        // Transparent Proxy Admins
        bytes4[] memory proxyAdminSelectors = _proxyAdminAMSelectors();
        functionRoles[0] = AMFunctionRole(
            "ProxyAdmin of AccessManager", getProxyAdmin(accessManager), proxyAdminSelectors, Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[1] = AMFunctionRole(
            "ProxyAdmin of OracleRegistry", getProxyAdmin(oracleRegistry), proxyAdminSelectors, Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[2] = AMFunctionRole(
            "ProxyAdmin of TokenRegistry", getProxyAdmin(tokenRegistry), proxyAdminSelectors, Roles.INFRA_UPGRADE_ROLE
        );

        // Registries
        functionRoles[3] =
            AMFunctionRole("OracleRegistry", oracleRegistry, _oracleRegistryAMSelectors(), Roles.INFRA_CONFIG_ROLE);
        functionRoles[4] =
            AMFunctionRole("TokenRegistry", tokenRegistry, _tokenRegistryAMSelectors(), Roles.INFRA_CONFIG_ROLE);
    }

    /// @dev The function roles of the instance-scoped contracts of a hub core, bridge adapter beacons aside.
    function hubCoreScopedAMFunctionRoles(HubCore memory deployment)
        internal
        view
        returns (AMFunctionRole[] memory functionRoles)
    {
        functionRoles = new AMFunctionRole[](9);

        // Transparent Proxy Admins
        bytes4[] memory proxyAdminSelectors = _proxyAdminAMSelectors();
        functionRoles[0] = AMFunctionRole(
            "ProxyAdmin of HubCoreRegistry",
            getProxyAdmin(address(deployment.hubCoreRegistry)),
            proxyAdminSelectors,
            Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[1] = AMFunctionRole(
            "ProxyAdmin of HubCoreFactory",
            getProxyAdmin(address(deployment.hubCoreFactory)),
            proxyAdminSelectors,
            Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[2] = AMFunctionRole(
            "ProxyAdmin of SwapModule",
            getProxyAdmin(address(deployment.swapModule)),
            proxyAdminSelectors,
            Roles.INFRA_UPGRADE_ROLE
        );

        // Upgradeable Beacons
        bytes4[] memory beaconSelectors = _beaconAMSelectors();
        functionRoles[3] = AMFunctionRole(
            "CaliberBeacon", address(deployment.caliberBeacon), beaconSelectors, Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[4] = AMFunctionRole(
            "MachineBeacon", address(deployment.machineBeacon), beaconSelectors, Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[5] = AMFunctionRole(
            "PreDepositVaultBeacon",
            address(deployment.preDepositVaultBeacon),
            beaconSelectors,
            Roles.INFRA_UPGRADE_ROLE
        );

        // Registry, swap module and factory
        functionRoles[6] = AMFunctionRole(
            "HubCoreRegistry",
            address(deployment.hubCoreRegistry),
            _hubCoreRegistryAMSelectors(),
            Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[7] = AMFunctionRole(
            "SwapModule", address(deployment.swapModule), _swapModuleAMSelectors(), Roles.INFRA_CONFIG_ROLE
        );
        functionRoles[8] = AMFunctionRole(
            "HubCoreFactory",
            address(deployment.hubCoreFactory),
            _hubCoreFactoryAMSelectors(),
            Roles.STRATEGY_DEPLOYMENT_ROLE
        );
    }

    /// @dev The function roles of the instance-scoped contracts of a spoke core, bridge adapter beacons aside.
    function spokeCoreScopedAMFunctionRoles(SpokeCore memory deployment)
        internal
        view
        returns (AMFunctionRole[] memory functionRoles)
    {
        functionRoles = new AMFunctionRole[](8);

        // Transparent Proxy Admins
        bytes4[] memory proxyAdminSelectors = _proxyAdminAMSelectors();
        functionRoles[0] = AMFunctionRole(
            "ProxyAdmin of SpokeCoreRegistry",
            getProxyAdmin(address(deployment.spokeCoreRegistry)),
            proxyAdminSelectors,
            Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[1] = AMFunctionRole(
            "ProxyAdmin of SpokeCoreFactory",
            getProxyAdmin(address(deployment.spokeCoreFactory)),
            proxyAdminSelectors,
            Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[2] = AMFunctionRole(
            "ProxyAdmin of SwapModule",
            getProxyAdmin(address(deployment.swapModule)),
            proxyAdminSelectors,
            Roles.INFRA_UPGRADE_ROLE
        );

        // Upgradeable Beacons
        bytes4[] memory beaconSelectors = _beaconAMSelectors();
        functionRoles[3] = AMFunctionRole(
            "CaliberBeacon", address(deployment.caliberBeacon), beaconSelectors, Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[4] = AMFunctionRole(
            "CaliberMailboxBeacon", address(deployment.caliberMailboxBeacon), beaconSelectors, Roles.INFRA_UPGRADE_ROLE
        );

        // Registry, swap module and factory
        functionRoles[5] = AMFunctionRole(
            "SpokeCoreRegistry",
            address(deployment.spokeCoreRegistry),
            _spokeCoreRegistryAMSelectors(),
            Roles.INFRA_UPGRADE_ROLE
        );
        functionRoles[6] = AMFunctionRole(
            "SwapModule", address(deployment.swapModule), _swapModuleAMSelectors(), Roles.INFRA_CONFIG_ROLE
        );
        functionRoles[7] = AMFunctionRole(
            "SpokeCoreFactory",
            address(deployment.spokeCoreFactory),
            _spokeCoreFactoryAMSelectors(),
            Roles.STRATEGY_DEPLOYMENT_ROLE
        );
    }

    /// @dev The function roles of the bridge configs, chain-scoped, and of their ProxyAdmins, in the order of
    ///      `bridgesData`.
    function bridgeConfigsAMFunctionRoles(
        BridgeData[] memory bridgesData,
        TransparentUpgradeableProxy[] memory bridgeConfigs
    ) internal view returns (AMFunctionRole[] memory functionRoles) {
        functionRoles = new AMFunctionRole[](2 * bridgesData.length);
        for (uint256 i; i < bridgesData.length; ++i) {
            uint16 bridgeId = bridgesData[i].bridgeId;
            string memory bridgeLabel = string.concat(", bridge id ", Strings.toString(bridgeId));
            address bridgeConfig = address(bridgeConfigs[i]);
            functionRoles[2 * i] = AMFunctionRole(
                string.concat("ProxyAdmin of BridgeConfig", bridgeLabel),
                getProxyAdmin(bridgeConfig),
                _proxyAdminAMSelectors(),
                Roles.INFRA_UPGRADE_ROLE
            );
            functionRoles[2 * i + 1] = AMFunctionRole(
                string.concat("BridgeConfig", bridgeLabel),
                bridgeConfig,
                _bridgeConfigAMSelectors(bridgeId),
                Roles.INFRA_CONFIG_ROLE
            );
        }
    }

    /// @dev The function roles of the bridge adapter beacons, instance-scoped, in the order of `bridgesData`.
    function bridgeAdapterBeaconsAMFunctionRoles(
        BridgeData[] memory bridgesData,
        UpgradeableBeacon[] memory bridgeAdapterBeacons
    ) internal pure returns (AMFunctionRole[] memory functionRoles) {
        functionRoles = new AMFunctionRole[](bridgesData.length);
        for (uint256 i; i < bridgesData.length; ++i) {
            functionRoles[i] = AMFunctionRole(
                string.concat("BridgeAdapterBeacon, bridge id ", Strings.toString(bridgesData[i].bridgeId)),
                address(bridgeAdapterBeacons[i]),
                _beaconAMSelectors(),
                Roles.INFRA_UPGRADE_ROLE
            );
        }
    }

    ///
    /// ACCESS MANAGER INFRA UTILS
    ///

    function _concat(bytes[] memory a, bytes[] memory b) internal pure returns (bytes[] memory calls) {
        calls = new bytes[](a.length + b.length);
        for (uint256 i; i < a.length; ++i) {
            calls[i] = a[i];
        }
        for (uint256 i; i < b.length; ++i) {
            calls[a.length + i] = b[i];
        }
    }

    function _concat(AMFunctionRole[] memory a, AMFunctionRole[] memory b)
        internal
        pure
        returns (AMFunctionRole[] memory functionRoles)
    {
        functionRoles = new AMFunctionRole[](a.length + b.length);
        for (uint256 i; i < a.length; ++i) {
            functionRoles[i] = a[i];
        }
        for (uint256 i; i < b.length; ++i) {
            functionRoles[a.length + i] = b[i];
        }
    }

    function _setTargetFunctionRoleCalls(AMFunctionRole[] memory functionRoles)
        internal
        pure
        returns (bytes[] memory calls)
    {
        calls = new bytes[](functionRoles.length);
        for (uint256 i; i < functionRoles.length; ++i) {
            calls[i] = _setTargetFunctionRoleCall(functionRoles[i]);
        }
    }

    function _setTargetFunctionRoleCall(AMFunctionRole memory functionRole) internal pure returns (bytes memory) {
        return abi.encodeCall(
            IAccessManager.setTargetFunctionRole, (functionRole.target, functionRole.selectors, functionRole.roleId)
        );
    }

    function _grantRoleCall(AMRoleGrant memory roleGrant) private pure returns (bytes memory) {
        require(roleGrant.account != address(0), "Base: zero roleGrant account");
        return abi.encodeCall(IAccessManager.grantRole, (roleGrant.roleId, roleGrant.account, roleGrant.executionDelay));
    }

    function _proxyAdminAMSelectors() internal pure returns (bytes4[] memory selectors) {
        selectors = new bytes4[](3);
        selectors[0] = ProxyAdmin.upgradeAndCall.selector;
        selectors[1] = Ownable.transferOwnership.selector;
        selectors[2] = Ownable.renounceOwnership.selector;
    }

    function _beaconAMSelectors() internal pure returns (bytes4[] memory selectors) {
        selectors = new bytes4[](3);
        selectors[0] = UpgradeableBeacon.upgradeTo.selector;
        selectors[1] = Ownable.transferOwnership.selector;
        selectors[2] = Ownable.renounceOwnership.selector;
    }

    function _hubCoreRegistryAMSelectors() internal pure returns (bytes4[] memory selectors) {
        selectors = new bytes4[](10);
        selectors[0] = ICoreRegistry.setCoreFactory.selector;
        selectors[1] = ICoreRegistry.setOracleRegistry.selector;
        selectors[2] = ICoreRegistry.setTokenRegistry.selector;
        selectors[3] = ICoreRegistry.setSwapModule.selector;
        selectors[4] = ICoreRegistry.setFlashLoanModule.selector;
        selectors[5] = ICoreRegistry.setCaliberBeacon.selector;
        selectors[6] = ICoreRegistry.setBridgeAdapterBeacon.selector;
        selectors[7] = ICoreRegistry.setBridgeConfig.selector;
        selectors[8] = IHubCoreRegistry.setMachineBeacon.selector;
        selectors[9] = IHubCoreRegistry.setPreDepositVaultBeacon.selector;
    }

    function _spokeCoreRegistryAMSelectors() internal pure returns (bytes4[] memory selectors) {
        selectors = new bytes4[](9);
        selectors[0] = ICoreRegistry.setCoreFactory.selector;
        selectors[1] = ICoreRegistry.setOracleRegistry.selector;
        selectors[2] = ICoreRegistry.setTokenRegistry.selector;
        selectors[3] = ICoreRegistry.setSwapModule.selector;
        selectors[4] = ICoreRegistry.setFlashLoanModule.selector;
        selectors[5] = ICoreRegistry.setCaliberBeacon.selector;
        selectors[6] = ICoreRegistry.setBridgeAdapterBeacon.selector;
        selectors[7] = ICoreRegistry.setBridgeConfig.selector;
        selectors[8] = ISpokeCoreRegistry.setCaliberMailboxBeacon.selector;
    }

    function _swapModuleAMSelectors() internal pure returns (bytes4[] memory selectors) {
        selectors = new bytes4[](1);
        selectors[0] = ISwapModule.setSwapperTargets.selector;
    }

    function _hubCoreFactoryAMSelectors() internal pure returns (bytes4[] memory selectors) {
        selectors = new bytes4[](4);
        selectors[0] = IHubCoreFactory.createPreDepositVault.selector;
        selectors[1] = IHubCoreFactory.createMachineFromPreDeposit.selector;
        selectors[2] = IHubCoreFactory.createMachine.selector;
        selectors[3] = IBridgeAdapterFactory.createBridgeAdapter.selector;
    }

    function _spokeCoreFactoryAMSelectors() internal pure returns (bytes4[] memory selectors) {
        selectors = new bytes4[](2);
        selectors[0] = ISpokeCoreFactory.createCaliber.selector;
        selectors[1] = IBridgeAdapterFactory.createBridgeAdapter.selector;
    }

    function _oracleRegistryAMSelectors() internal pure returns (bytes4[] memory selectors) {
        selectors = new bytes4[](3);
        selectors[0] = IOracleRegistry.setFeedRoute.selector;
        selectors[1] = IOracleRegistry.clearFeedRoute.selector;
        selectors[2] = IOracleRegistry.setFeedStaleThreshold.selector;
    }

    function _tokenRegistryAMSelectors() internal pure returns (bytes4[] memory selectors) {
        selectors = new bytes4[](1);
        selectors[0] = ITokenRegistry.setToken.selector;
    }

    function _bridgeConfigAMSelectors(uint16 bridgeId) internal pure returns (bytes4[] memory selectors) {
        if (bridgeId == ACROSS_V3_BRIDGE_ID) {
            selectors = new bytes4[](1);
            selectors[0] = IAcrossV3BridgeConfig.setForeignChainSupported.selector;
        } else if (bridgeId == LAYER_ZERO_V2_BRIDGE_ID) {
            selectors = new bytes4[](3);
            selectors[0] = ILayerZeroV2BridgeConfig.setLzEndpointId.selector;
            selectors[1] = ILayerZeroV2BridgeConfig.setOft.selector;
            selectors[2] = ILayerZeroV2BridgeConfig.setForeignToken.selector;
        } else if (bridgeId == CCTP_V2_BRIDGE_ID) {
            selectors = new bytes4[](2);
            selectors[0] = ICctpV2BridgeConfig.setCctpDomain.selector;
            selectors[1] = ICctpV2BridgeConfig.setForeignToken.selector;
        } else {
            revert("Bridge not supported");
        }
    }

    /// @dev Function roles of a standalone OracleRegistry, for unit tests.
    function _setupOracleRegistryAMFunctionRoles(AccessManagerUpgradeable accessManager, address _oracleRegistry)
        internal
    {
        accessManager.setTargetFunctionRole(_oracleRegistry, _oracleRegistryAMSelectors(), Roles.INFRA_CONFIG_ROLE);
    }

    /// @dev Function roles of a standalone TokenRegistry, for unit tests.
    function _setupTokenRegistryAMFunctionRoles(AccessManagerUpgradeable accessManager, address _tokenRegistry)
        internal
    {
        accessManager.setTargetFunctionRole(_tokenRegistry, _tokenRegistryAMSelectors(), Roles.INFRA_CONFIG_ROLE);
    }

    /// @dev Function roles of a standalone bridge config and of its ProxyAdmin, for unit tests.
    function _setupBridgeConfigAMFunctionRoles(address _accessManager, uint16 bridgeId, address _bridgeConfig)
        internal
    {
        IAccessManager(_accessManager)
            .setTargetFunctionRole(getProxyAdmin(_bridgeConfig), _proxyAdminAMSelectors(), Roles.INFRA_UPGRADE_ROLE);
        IAccessManager(_accessManager)
            .setTargetFunctionRole(_bridgeConfig, _bridgeConfigAMSelectors(bridgeId), Roles.INFRA_CONFIG_ROLE);
    }

    ///
    /// DEPLOYMENT UTILS
    ///

    function _deployAccessManager(address _initialAMAdmin, address _proxyOwner)
        internal
        returns (AccessManagerUpgradeable accessManager)
    {
        address implem = _deployCode(type(AccessManagerUpgradeable).creationCode, 0);
        accessManager = AccessManagerUpgradeable(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(
                        implem, _proxyOwner, abi.encodeCall(AccessManagerUpgradeable.initialize, (_initialAMAdmin))
                    )
                ),
                ACCESS_MANAGER_SALT_DOMAIN
            )
        );
    }

    function _deployHubCoreRegistry(
        address _proxyOwner,
        address _oracleRegistry,
        address _tokenRegistry,
        address _accessManager
    ) internal returns (HubCoreRegistry hubCoreRegistry) {
        address implem = _deployCode(type(HubCoreRegistry).creationCode, 0);
        return HubCoreRegistry(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(
                        implem,
                        _proxyOwner,
                        abi.encodeCall(HubCoreRegistry.initialize, (_oracleRegistry, _tokenRegistry, _accessManager))
                    )
                ),
                _instanceSalt(CORE_REGISTRY_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployHubCoreFactory(address _proxyOwner, address _hubCoreRegistry, address _accessManager)
        internal
        returns (HubCoreFactory spokeCoreFactory)
    {
        address implem =
            _deployCode(abi.encodePacked(type(HubCoreFactory).creationCode, abi.encode(_hubCoreRegistry)), 0);
        return HubCoreFactory(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(implem, _proxyOwner, abi.encodeCall(HubCoreFactory.initialize, (_accessManager)))
                ),
                _instanceSalt(CORE_FACTORY_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deploySpokeCoreRegistry(
        address _proxyOwner,
        address _oracleRegistry,
        address _tokenRegistry,
        address _accessManager
    ) internal returns (SpokeCoreRegistry spokeCoreRegistry) {
        address implem = _deployCode(type(SpokeCoreRegistry).creationCode, 0);
        return SpokeCoreRegistry(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(
                        implem,
                        _proxyOwner,
                        abi.encodeCall(SpokeCoreRegistry.initialize, (_oracleRegistry, _tokenRegistry, _accessManager))
                    )
                ),
                _instanceSalt(CORE_REGISTRY_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deploySpokeCoreFactory(address _proxyOwner, address _spokeCoreRegistry, address _accessManager)
        internal
        returns (SpokeCoreFactory spokeCoreFactory)
    {
        address implem = _deployCode(
            abi.encodePacked(type(SpokeCoreFactory).creationCode, abi.encode(_spokeCoreRegistry)), 0
        );
        return SpokeCoreFactory(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(implem, _proxyOwner, abi.encodeCall(SpokeCoreFactory.initialize, (_accessManager)))
                ),
                _instanceSalt(CORE_FACTORY_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployOracleRegistry(address _proxyOwner, address _accessManager)
        internal
        returns (OracleRegistry oracleRegistry)
    {
        address implem = _deployCode(type(OracleRegistry).creationCode, 0);
        oracleRegistry = OracleRegistry(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(implem, _proxyOwner, abi.encodeCall(OracleRegistry.initialize, (_accessManager)))
                ),
                ORACLE_REGISTRY_SALT_DOMAIN
            )
        );
    }

    function _deployTokenRegistry(address _proxyOwner, address _accessManager)
        internal
        returns (TokenRegistry tokenRegistry)
    {
        address implem = _deployCode(type(TokenRegistry).creationCode, 0);
        tokenRegistry = TokenRegistry(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(implem, _proxyOwner, abi.encodeCall(TokenRegistry.initialize, (_accessManager)))
                ),
                TOKEN_REGISTRY_SALT_DOMAIN
            )
        );
    }

    function _deploySwapModule(address _proxyOwner, address _coreRegistry, address _accessManager)
        internal
        returns (SwapModule swapModule)
    {
        address implem = _deployCode(abi.encodePacked(type(SwapModule).creationCode, abi.encode(_coreRegistry)), 0);
        swapModule = SwapModule(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(implem, _proxyOwner, abi.encodeCall(SwapModule.initialize, (_accessManager)))
                ),
                _instanceSalt(SWAP_MODULE_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployWeirollVM() internal virtual returns (address weirollVM) {
        return _deployCode(getWeirollVMCode(), WEIROLL_VM_SALT_DOMAIN);
    }

    function _deployMachineBeacon(address _proxyOwner, address _hubCoreRegistry, address _creForwarder)
        internal
        returns (UpgradeableBeacon caliberBeacon)
    {
        address implem = _deployCode(
            abi.encodePacked(type(Machine).creationCode, abi.encode(_hubCoreRegistry, _creForwarder)), 0
        );
        return UpgradeableBeacon(
            _deployCode(
                abi.encodePacked(type(UpgradeableBeacon).creationCode, abi.encode(implem, _proxyOwner)),
                _instanceSalt(MACHINE_BEACON_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployPreDepositVaultBeacon(address _proxyOwner, address _hubCoreRegistry)
        internal
        returns (UpgradeableBeacon preDepositVaultBeacon)
    {
        address implem =
            _deployCode(abi.encodePacked(type(PreDepositVault).creationCode, abi.encode(_hubCoreRegistry)), 0);
        return UpgradeableBeacon(
            _deployCode(
                abi.encodePacked(type(UpgradeableBeacon).creationCode, abi.encode(implem, _proxyOwner)),
                _instanceSalt(PRE_DEPOSIT_VAULT_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployCaliberBeacon(address _proxyOwner, address _coreRegistry, address _weirollVM)
        internal
        returns (UpgradeableBeacon caliberBeacon)
    {
        address implem =
            _deployCode(abi.encodePacked(type(Caliber).creationCode, abi.encode(_coreRegistry, _weirollVM)), 0);
        return UpgradeableBeacon(
            _deployCode(
                abi.encodePacked(type(UpgradeableBeacon).creationCode, abi.encode(implem, _proxyOwner)),
                _instanceSalt(CALIBER_BEACON_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployCaliberMailboxBeacon(address _proxyOwner, address _spokeCoreRegistry, uint256 _hubChainId)
        internal
        returns (UpgradeableBeacon caliberMailboxBeacon)
    {
        address implem = _deployCode(
            abi.encodePacked(type(CaliberMailbox).creationCode, abi.encode(_spokeCoreRegistry, _hubChainId)), 0
        );
        return UpgradeableBeacon(
            _deployCode(
                abi.encodePacked(type(UpgradeableBeacon).creationCode, abi.encode(implem, _proxyOwner)),
                _instanceSalt(CALIBER_MAILBOX_BEACON_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployAcrossV3BridgeConfig(address _proxyOwner, address _accessManager)
        internal
        returns (AcrossV3BridgeConfig acrossV3BridgeConfig)
    {
        address implem = _deployCode(type(AcrossV3BridgeConfig).creationCode, 0);
        return AcrossV3BridgeConfig(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(implem, _proxyOwner, abi.encodeCall(AcrossV3BridgeConfig.initialize, (_accessManager)))
                ),
                ACROSS_V3_BRIDGE_CONFIG_SALT_DOMAIN
            )
        );
    }

    function _deployAcrossV3BridgeAdapterBeacon(address _beaconOwner, address _coreRegistry, address _acrossV3SpokePool)
        internal
        returns (UpgradeableBeacon acrossV3BridgeAdapterBeacon)
    {
        address implem = _deployCode(
            abi.encodePacked(type(AcrossV3BridgeAdapter).creationCode, abi.encode(_coreRegistry, _acrossV3SpokePool)), 0
        );
        return UpgradeableBeacon(
            _deployCode(
                abi.encodePacked(type(UpgradeableBeacon).creationCode, abi.encode(implem, _beaconOwner)),
                _instanceSalt(ACROSS_V3_BRIDGE_ADAPTER_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployLayerZeroV2BridgeConfig(address _proxyOwner, address _accessManager)
        internal
        returns (LayerZeroV2BridgeConfig layerZeroV2BridgeConfig)
    {
        address implem = _deployCode(type(LayerZeroV2BridgeConfig).creationCode, 0);
        return LayerZeroV2BridgeConfig(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(
                        implem, _proxyOwner, abi.encodeCall(LayerZeroV2BridgeConfig.initialize, (_accessManager))
                    )
                ),
                LAYER_ZERO_V2_BRIDGE_CONFIG_SALT_DOMAIN
            )
        );
    }

    function _deployLayerZeroV2BridgeAdapterBeacon(
        address _beaconOwner,
        address _coreRegistry,
        address _layerZeroEndpoint
    ) internal returns (UpgradeableBeacon layerZeroV2BridgeAdapterBeacon) {
        address implem = _deployCode(
            abi.encodePacked(
                type(LayerZeroV2BridgeAdapter).creationCode, abi.encode(_coreRegistry, _layerZeroEndpoint)
            ),
            0
        );
        return UpgradeableBeacon(
            _deployCode(
                abi.encodePacked(type(UpgradeableBeacon).creationCode, abi.encode(implem, _beaconOwner)),
                _instanceSalt(LAYER_ZERO_V2_BRIDGE_ADAPTER_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployCctpV2BridgeConfig(address _proxyOwner, address _accessManager)
        internal
        returns (CctpV2BridgeConfig cctpV2BridgeConfig)
    {
        address implem = _deployCode(type(CctpV2BridgeConfig).creationCode, 0);
        return CctpV2BridgeConfig(
            _deployCode(
                abi.encodePacked(
                    type(TransparentUpgradeableProxy).creationCode,
                    abi.encode(implem, _proxyOwner, abi.encodeCall(CctpV2BridgeConfig.initialize, (_accessManager)))
                ),
                CCTP_V2_BRIDGE_CONFIG_SALT_DOMAIN
            )
        );
    }

    function _deployCctpV2BridgeAdapterBeacon(
        address _beaconOwner,
        address _coreRegistry,
        address _tokenMessenger,
        address _messageTransmitter
    ) internal returns (UpgradeableBeacon cctpV2BridgeAdapterBeacon) {
        address implem = _deployCode(
            abi.encodePacked(
                type(CctpV2BridgeAdapter).creationCode, abi.encode(_coreRegistry, _tokenMessenger, _messageTransmitter)
            ),
            0
        );
        return UpgradeableBeacon(
            _deployCode(
                abi.encodePacked(type(UpgradeableBeacon).creationCode, abi.encode(implem, _beaconOwner)),
                _instanceSalt(CCTP_V2_BRIDGE_ADAPTER_SALT_DOMAIN, _instanceId)
            )
        );
    }

    function _deployCode(bytes memory bytecode, bytes32) internal virtual returns (address) {
        address addr;
        assembly {
            addr := create(0, add(bytecode, 0x20), mload(bytecode))
        }

        require(addr != address(0), "Deployment failed");

        return addr;
    }
}
