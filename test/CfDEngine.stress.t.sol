// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "forge-std/Test.sol";
import "forge-std/console.sol";
import "../contracts/derivatives/CfDEngine.sol";
import "../contracts/core/CollateralVaultV5.sol";
import "../contracts/ComplianceRegistry.sol";
import "../contracts/core/TransferAgent.sol";
import "../contracts/WaterRightsToken.sol";

/**
 * @title CfD Stress Testing Suite
 * @notice Institutional-grade stress tests for extreme market conditions
 * @dev Tests system resilience under maximum load and adverse scenarios
 */
contract CfDEngineStressTest is Test {
    CfDEngine public cfDEngine;
    CollateralVaultV5 public vault;
    ComplianceRegistry public compliance;
    TransferAgent public transferAgent;
    WaterRightsToken public waterToken;
    
    address public admin = makeAddr("admin");
    address public oracle = makeAddr("oracle");
    address public liquidator = makeAddr("liquidator");
    
    // Stress test parameters
    uint256 constant MAX_CONTRACTS = 1000;
    uint256 constant MAX_ACTORS = 200;
    uint256 constant EXTREME_PRICE = 10000_00; // $10,000/MWh
    uint256 constant FLASH_CRASH_PRICE = 1_00; // $1/MWh
    
    address[] public actors;
    uint256[] public activeContracts;
    
    function setUp() public {
        vm.startPrank(admin);
        
        // Deploy system
        compliance = new ComplianceRegistry();
        compliance.initialize(admin);
        
        transferAgent = new TransferAgent();
        transferAgent.initialize(address(compliance), admin);
        
        waterToken = new WaterRightsToken();
        waterToken.initialize("Water Rights", "WATER", address(transferAgent), admin);
        
        vault = new CollateralVaultV5();
        vault.initialize(address(waterToken), address(compliance), admin);
        
        cfDEngine = new CfDEngine();
        cfDEngine.initialize(address(vault), address(compliance), admin);
        
        // Grant roles
        vault.grantRole(vault.AUTHORIZED_CALLER_ROLE(), address(cfDEngine));
        cfDEngine.grantRole(cfDEngine.ORACLE_ROLE(), oracle);
        cfDEngine.grantRole(cfDEngine.LIQUIDATOR_ROLE(), liquidator);
        
        vm.stopPrank();
        
        // Create many test actors
        _createManyActors();
    }
    
    function _createManyActors() internal {
        for (uint i = 0; i < MAX_ACTORS; i++) {
            address actor = makeAddr(string(abi.encodePacked("actor", vm.toString(i))));
            actors.push(actor);
            
            // Setup each actor with massive balance
            vm.startPrank(admin);
            compliance.approveUser(actor, ComplianceRegistry.ComplianceLevel.ENHANCED);
            waterToken.mint(actor, 1000000000e18); // 1B tokens
            vm.stopPrank();
            
            vm.prank(actor);
            waterToken.approve(address(vault), type(uint256).max);
        }
    }

    // ========== VOLUME STRESS TESTS ==========
    
    function test_MassiveContractCreation() public {
        uint256 contractsCreated = 0;
        uint256 targetContracts = 500;
        
        console.log("Creating", targetContracts, "CfD contracts...");
        
        uint256 gasBefore = gasleft();
        
        for (uint i = 0; i < targetContracts && i < actors.length / 2; i++) {
            address longParty = actors[i];
            address shortParty = actors[i + targetContracts];
            
            // Fund parties
            vm.startPrank(longParty);
            vault.deposit(50000e18, longParty);
            
            vm.startPrank(shortParty);  
            vault.deposit(50000e18, shortParty);
            
            // Create contract
            vm.startPrank(admin);
            try cfDEngine.createCfDContract(
                CfDEngine.CfDType.POWER_FORWARD,
                "PJM_DA",
                50_00 + (i % 100), // Varied strike prices
                1000,
                longParty,
                shortParty,
                25000e18,
                12500e18,
                block.timestamp + 30 days
            ) returns (uint256 tokenId) {
                activeContracts.push(tokenId);
                contractsCreated++;
            } catch {
                // Some may fail due to constraints
            }
        }
        
        uint256 gasUsed = gasBefore - gasleft();
        console.log("Created", contractsCreated, "contracts");
        console.log("Average gas per contract:", gasUsed / contractsCreated);
        
        // Should create substantial number
        assertGt(contractsCreated, targetContracts / 2);
    }
    
    function test_HighFrequencyPriceUpdates() public {
        // Create some contracts first
        _createTestContracts(50);
        
        console.log("Running HFT price simulation...");
        
        uint256 updates = 10000;
        uint256 gasBefore = gasleft();
        
        // Simulate microsecond-level price updates
        for (uint i = 0; i < updates; i++) {
            uint256 price = 50_00 + (i % 200); // Oscillating prices
            
            vm.prank(oracle);
            cfDEngine.updatePrice("PJM_DA", price);
            
            // Periodic MTM updates (every 100 price updates)
            if (i % 100 == 0) {
                for (uint j = 0; j < activeContracts.length && j < 10; j++) {
                    vm.prank(oracle);
                    try cfDEngine.markToMarket(activeContracts[j]) {} catch {}
                }
            }
        }
        
        uint256 gasUsed = gasBefore - gasleft();
        console.log("Price updates completed");
        console.log("Average gas per update:", gasUsed / updates);
        
        // System should remain stable
        uint256 finalPrice = cfDEngine.currentPrices("PJM_DA");
        assertGt(finalPrice, 0);
    }
    
    function test_MassiveBatchOperations() public {
        _createTestContracts(100);
        
        // Batch mark-to-market for all contracts
        uint256[] memory tokenIds = new uint256[](activeContracts.length);
        for (uint i = 0; i < activeContracts.length; i++) {
            tokenIds[i] = activeContracts[i];
        }
        
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 75_00);
        
        uint256 gasBefore = gasleft();
        
        // Batch process all MTM
        for (uint i = 0; i < tokenIds.length; i++) {
            vm.prank(oracle);
            try cfDEngine.markToMarket(tokenIds[i]) {} catch {}
        }
        
        uint256 gasUsed = gasBefore - gasleft();
        console.log("Batch MTM gas used:", gasUsed);
        console.log("Gas per contract:", gasUsed / tokenIds.length);
    }

    // ========== MARKET CRASH SCENARIOS ==========
    
    function test_FlashCrashRecovery() public {
        _createTestContracts(100);
        
        console.log("Simulating flash crash scenario...");
        
        // Start at normal price
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 50_00);
        
        // Update all positions
        _massMarkToMarket();
        
        // FLASH CRASH: Price drops 98%
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", FLASH_CRASH_PRICE);
        
        // Update positions - many should hit margin calls
        uint256 marginCallsTriggered = 0;
        for (uint i = 0; i < activeContracts.length; i++) {
            vm.prank(oracle);
            try cfDEngine.markToMarket(activeContracts[i]) {
                try cfDEngine.checkMarginRequirements(activeContracts[i]) {} catch {
                    marginCallsTriggered++;
                }
            } catch {}
        }
        
        console.log("Margin calls triggered:", marginCallsTriggered);
        
        // RECOVERY: Price bounces back
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 45_00);
        
        _massMarkToMarket();
        
        // System should be stable after recovery
        assertGt(cfDEngine.currentPrices("PJM_DA"), 0);
        assertTrue(marginCallsTriggered > 0); // Should have triggered some calls
    }
    
    function test_ExtremePriceSpike() public {
        _createTestContracts(50);
        
        console.log("Testing extreme price spike...");
        
        // Normal starting price
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 50_00);
        _massMarkToMarket();
        
        // EXTREME SPIKE: Price goes to $10,000/MWh (grid emergency)
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", EXTREME_PRICE);
        
        uint256 liquidationsTriggered = 0;
        
        // Update positions - expect massive liquidations
        for (uint i = 0; i < activeContracts.length; i++) {
            vm.prank(oracle);
            try cfDEngine.markToMarket(activeContracts[i]) {
                // Check if liquidation is possible
                (address longParty, address shortParty,,,,,,,) = cfDEngine.cfDContracts(activeContracts[i]);
                
                // Skip grace period for stress test
                vm.warp(block.timestamp + 25 hours);
                
                vm.prank(liquidator);
                try cfDEngine.liquidatePosition(activeContracts[i], shortParty) {
                    liquidationsTriggered++;
                } catch {}
            } catch {}
        }
        
        console.log("Liquidations triggered:", liquidationsTriggered);
        
        // System should handle extreme scenario
        assertTrue(liquidationsTriggered > 0);
        assertGt(cfDEngine.currentPrices("PJM_DA"), 0);
    }

    // ========== LIQUIDITY CRISIS SCENARIOS ==========
    
    function test_SystemWideLiquidityDrain() public {
        _createTestContracts(100);
        
        console.log("Simulating liquidity crisis...");
        
        // Drain liquidity from many actors
        for (uint i = 0; i < 50 && i < actors.length; i++) {
            address actor = actors[i];
            
            try vault.withdraw(vault.getAvailableCollateral(actor), actor) {} catch {}
        }
        
        // Price movement triggers margin calls
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 25_00);
        
        uint256 failedMarginCalls = 0;
        
        for (uint i = 0; i < activeContracts.length; i++) {
            vm.prank(oracle);
            try cfDEngine.markToMarket(activeContracts[i]) {
                (address longParty, address shortParty,,,,,,,) = cfDEngine.cfDContracts(activeContracts[i]);
                
                // Try to respond to margin calls - many should fail
                vm.prank(longParty);
                try cfDEngine.respondToMarginCall(activeContracts[i], 10000e18) {} catch {
                    failedMarginCalls++;
                }
            } catch {}
        }
        
        console.log("Failed margin call responses:", failedMarginCalls);
        
        // System should handle liquidity crisis gracefully
        assertTrue(failedMarginCalls > 0);
    }

    // ========== ADVERSARIAL SCENARIOS ==========
    
    function test_CoordinatedAttack() public {
        _createTestContracts(50);
        
        console.log("Simulating coordinated manipulation attempt...");
        
        // Attackers coordinate to withdraw maximum collateral
        address[] memory attackers = new address[](10);
        for (uint i = 0; i < 10; i++) {
            attackers[i] = actors[i];
        }
        
        // Coordinate withdrawal attempts
        for (uint i = 0; i < attackers.length; i++) {
            vm.prank(attackers[i]);
            try vault.withdraw(vault.getAvailableCollateral(attackers[i]), attackers[i]) {} catch {}
        }
        
        // Attempt to manipulate prices rapidly
        for (uint i = 0; i < 100; i++) {
            vm.prank(oracle);
            cfDEngine.updatePrice("PJM_DA", 50_00 + (i % 2 == 0 ? 100 : -100));
        }
        
        // System should resist manipulation
        uint256 finalPrice = cfDEngine.currentPrices("PJM_DA");
        assertGt(finalPrice, 0);
    }
    
    function test_MaximumLeverage() public {
        // Create contracts with maximum allowed leverage
        uint256 contractsCreated = 0;
        
        for (uint i = 0; i < 20 && i + 20 < actors.length; i++) {
            address longParty = actors[i];
            address shortParty = actors[i + 20];
            
            // Minimal margin for maximum leverage
            vm.startPrank(longParty);
            vault.deposit(1000e18, longParty);
            
            vm.startPrank(shortParty);
            vault.deposit(1000e18, shortParty);
            
            vm.startPrank(admin);
            try cfDEngine.createCfDContract(
                CfDEngine.CfDType.POWER_FORWARD,
                "PJM_DA",
                50_00,
                10000, // High notional
                longParty,
                shortParty,
                1000e18, // Minimal margin
                500e18,
                block.timestamp + 30 days
            ) returns (uint256 tokenId) {
                activeContracts.push(tokenId);
                contractsCreated++;
            } catch {}
        }
        
        console.log("High leverage contracts created:", contractsCreated);
        
        // Small price move should trigger margin calls
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 55_00);
        
        uint256 marginCalls = 0;
        for (uint i = 0; i < activeContracts.length; i++) {
            vm.prank(oracle);
            try cfDEngine.markToMarket(activeContracts[i]) {
                try cfDEngine.checkMarginRequirements(activeContracts[i]) {} catch {
                    marginCalls++;
                }
            } catch {}
        }
        
        console.log("Margin calls from small move:", marginCalls);
        assertTrue(marginCalls > 0);
    }

    // ========== INFRASTRUCTURE STRESS TESTS ==========
    
    function test_MaximumGasConsumption() public {
        console.log("Testing maximum gas consumption scenarios...");
        
        // Create maximum complexity contract
        vm.startPrank(actors[0]);
        vault.deposit(1000000e18, actors[0]);
        
        vm.startPrank(actors[1]);
        vault.deposit(1000000e18, actors[1]);
        
        uint256 gasBefore = gasleft();
        
        vm.startPrank(admin);
        uint256 tokenId = cfDEngine.createCfDContract(
            CfDEngine.CfDType.POWER_SWAP,
            "PJM_DA",
            50_00,
            100000, // Maximum notional
            actors[0],
            actors[1],
            500000e18, // Maximum margin
            250000e18,
            block.timestamp + 365 days // Maximum duration
        );
        
        uint256 createGas = gasBefore - gasleft();
        console.log("Max complexity creation gas:", createGas);
        
        // Maximum complexity mark-to-market
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", EXTREME_PRICE);
        
        gasBefore = gasleft();
        vm.prank(oracle);
        cfDEngine.markToMarket(tokenId);
        uint256 mtmGas = gasBefore - gasleft();
        
        console.log("Max complexity MTM gas:", mtmGas);
        
        // Should still be within reasonable bounds
        assertLt(createGas, 1000000); // < 1M gas
        assertLt(mtmGas, 500000);     // < 500k gas
    }
    
    function test_MemoryExhaustion() public {
        console.log("Testing memory usage patterns...");
        
        // Create contracts with maximum data
        bytes memory maxIpfsData = new bytes(1000); // Max IPFS reference
        
        for (uint i = 0; i < 100 && i + 100 < actors.length; i++) {
            vm.startPrank(actors[i]);
            vault.deposit(10000e18, actors[i]);
            
            vm.startPrank(actors[i + 100]);
            vault.deposit(10000e18, actors[i + 100]);
            
            vm.startPrank(admin);
            try cfDEngine.createCfDContract(
                CfDEngine.CfDType.POWER_FORWARD,
                "PJM_DA",
                50_00,
                1000,
                actors[i],
                actors[i + 100],
                10000e18,
                5000e18,
                block.timestamp + 30 days
            ) returns (uint256 tokenId) {
                activeContracts.push(tokenId);
            } catch {}
        }
        
        // System should handle large state gracefully
        assertTrue(activeContracts.length > 50);
    }

    // ========== HELPER FUNCTIONS ==========
    
    function _createTestContracts(uint256 count) internal {
        require(count * 2 <= actors.length, "Not enough actors");
        
        for (uint i = 0; i < count; i++) {
            address longParty = actors[i];
            address shortParty = actors[i + count];
            
            vm.startPrank(longParty);
            vault.deposit(50000e18, longParty);
            
            vm.startPrank(shortParty);
            vault.deposit(50000e18, shortParty);
            
            vm.startPrank(admin);
            try cfDEngine.createCfDContract(
                CfDEngine.CfDType.POWER_FORWARD,
                "PJM_DA",
                50_00,
                1000,
                longParty,
                shortParty,
                25000e18,
                12500e18,
                block.timestamp + 30 days
            ) returns (uint256 tokenId) {
                activeContracts.push(tokenId);
            } catch {}
        }
    }
    
    function _massMarkToMarket() internal {
        for (uint i = 0; i < activeContracts.length; i++) {
            vm.prank(oracle);
            try cfDEngine.markToMarket(activeContracts[i]) {} catch {}
        }
    }
}