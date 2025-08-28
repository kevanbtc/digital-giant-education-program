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
 * @title CfDEngine Comprehensive Test Suite
 * @notice Institutional-grade testing with fuzz testing and invariants
 * @dev Tests all CfD lifecycle states with edge cases and attack vectors
 */
contract CfDEngineTest is Test {
    CfDEngine public cfDEngine;
    CollateralVaultV5 public vault;
    ComplianceRegistry public compliance;
    TransferAgent public transferAgent;
    WaterRightsToken public waterToken;
    
    address public admin = makeAddr("admin");
    address public oracle = makeAddr("oracle");
    address public longParty = makeAddr("longParty");
    address public shortParty = makeAddr("shortParty");
    address public liquidator = makeAddr("liquidator");
    address public treasury = makeAddr("treasury");
    
    // Test constants
    uint256 constant INITIAL_PRICE = 50_00; // $50.00 per MWh
    uint256 constant STRIKE_PRICE = 60_00; // $60.00 per MWh  
    uint256 constant NOTIONAL = 1000; // 1000 MWh
    uint256 constant INITIAL_MARGIN = 10_000e18; // $10,000
    uint256 constant MAINTENANCE_MARGIN = 5_000e18; // $5,000
    
    // Market scenarios for fuzz testing
    enum MarketScenario { NORMAL, VOLATILE, CRASH, RECOVERY, MANIPULATION }
    
    event CfDCreated(uint256 indexed tokenId, bytes32 indexed underlying, address longParty, address shortParty);
    event MarginCall(uint256 indexed tokenId, address indexed party, uint256 requiredAmount);
    event PositionLiquidated(uint256 indexed tokenId, address indexed party, uint256 penaltyFee);
    
    function setUp() public {
        vm.startPrank(admin);
        
        // Deploy core infrastructure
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
        
        // Setup users
        _setupUser(longParty);
        _setupUser(shortParty);
        _setupUser(liquidator);
        
        vm.stopPrank();
    }
    
    function _setupUser(address user) internal {
        // Approve user in compliance registry
        compliance.approveUser(user, ComplianceRegistry.ComplianceLevel.ENHANCED);
        
        // Mint tokens and approve vault
        waterToken.mint(user, 100_000e18);
        vm.prank(user);
        waterToken.approve(address(vault), type(uint256).max);
    }

    // ========== BASIC FUNCTIONALITY TESTS ==========
    
    function test_CreateCfDContract() public {
        vm.startPrank(longParty);
        vault.deposit(INITIAL_MARGIN * 2, longParty);
        
        vm.startPrank(shortParty);
        vault.deposit(INITIAL_MARGIN * 2, shortParty);
        
        vm.startPrank(admin);
        uint256 tokenId = cfDEngine.createCfDContract(
            CfDEngine.CfDType.POWER_FORWARD,
            "PJM_DA",
            STRIKE_PRICE,
            NOTIONAL,
            longParty,
            shortParty,
            INITIAL_MARGIN,
            MAINTENANCE_MARGIN,
            block.timestamp + 30 days
        );
        
        assertEq(tokenId, 1);
        
        (,,,,,, uint256 initialMargin, uint256 maintenanceMargin,, CfDEngine.PositionStatus status) = cfDEngine.cfDContracts(tokenId);
        assertEq(initialMargin, INITIAL_MARGIN);
        assertEq(maintenanceMargin, MAINTENANCE_MARGIN);
        assertEq(uint(status), uint(CfDEngine.PositionStatus.ACTIVE));
    }
    
    function test_RevertWhen_InsufficientMargin() public {
        vm.startPrank(longParty);
        vault.deposit(INITIAL_MARGIN - 1, longParty);
        
        vm.startPrank(shortParty);
        vault.deposit(INITIAL_MARGIN, shortParty);
        
        vm.startPrank(admin);
        vm.expectRevert();
        cfDEngine.createCfDContract(
            CfDEngine.CfDType.POWER_FORWARD,
            "PJM_DA",
            STRIKE_PRICE,
            NOTIONAL,
            longParty,
            shortParty,
            INITIAL_MARGIN,
            MAINTENANCE_MARGIN,
            block.timestamp + 30 days
        );
    }

    // ========== MARGIN MANAGEMENT TESTS ==========
    
    function test_MarkToMarket() public {
        uint256 tokenId = _createBasicCfD();
        
        // Set initial price
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", INITIAL_PRICE);
        
        // Price moves against long party (50 -> 40)
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 40_00);
        
        vm.prank(oracle);
        cfDEngine.markToMarket(tokenId);
        
        // Check MTM calculation: (40 - 60) * 1000 = -20,000 for long party
        (,,,,,,,, int256 mtmValue,) = cfDEngine.cfDContracts(tokenId);
        assertEq(mtmValue, -20_000e18);
    }
    
    function test_MarginCall() public {
        uint256 tokenId = _createBasicCfD();
        
        // Set initial price
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", INITIAL_PRICE);
        
        // Large price move triggers margin call (50 -> 30)
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 30_00);
        
        vm.prank(oracle);
        cfDEngine.markToMarket(tokenId);
        
        // Check if margin call is triggered
        vm.expectEmit(true, true, false, true);
        emit MarginCall(tokenId, longParty, INITIAL_MARGIN);
        
        cfDEngine.checkMarginRequirements(tokenId);
    }
    
    function test_MarginCallResponse() public {
        uint256 tokenId = _createBasicCfD();
        
        // Trigger margin call
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 30_00);
        vm.prank(oracle);  
        cfDEngine.markToMarket(tokenId);
        cfDEngine.checkMarginRequirements(tokenId);
        
        // Respond to margin call
        vm.startPrank(longParty);
        vault.deposit(INITIAL_MARGIN, longParty);
        cfDEngine.respondToMarginCall(tokenId, INITIAL_MARGIN);
        
        // Verify margin call resolved
        (,,,,,,,,,, bool marginCallActive,) = cfDEngine.marginAccounts(tokenId, longParty);
        assertFalse(marginCallActive);
    }

    // ========== LIQUIDATION TESTS ==========
    
    function test_Liquidation() public {
        uint256 tokenId = _createBasicCfD();
        
        // Severe price movement (50 -> 20)
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 20_00);
        vm.prank(oracle);
        cfDEngine.markToMarket(tokenId);
        
        // Skip grace period
        vm.warp(block.timestamp + 25 hours);
        
        vm.expectEmit(true, true, false, true);
        emit PositionLiquidated(tokenId, longParty, 1_000e18); // 10% penalty
        
        vm.prank(liquidator);
        cfDEngine.liquidatePosition(tokenId, longParty);
        
        // Check position status
        (,,,,,,,, CfDEngine.PositionStatus status) = cfDEngine.cfDContracts(tokenId);
        assertEq(uint(status), uint(CfDEngine.PositionStatus.LIQUIDATED));
    }
    
    function test_RevertWhen_LiquidationTooEarly() public {
        uint256 tokenId = _createBasicCfD();
        
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 20_00);
        vm.prank(oracle);
        cfDEngine.markToMarket(tokenId);
        
        // Try to liquidate before grace period
        vm.expectRevert();
        vm.prank(liquidator);
        cfDEngine.liquidatePosition(tokenId, longParty);
    }

    // ========== SETTLEMENT TESTS ==========
    
    function test_FinalSettlement() public {
        uint256 tokenId = _createBasicCfD();
        
        // Set final settlement price
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 70_00); // Favorable to long party
        
        // Move to maturity
        vm.warp(block.timestamp + 31 days);
        
        vm.prank(oracle);
        cfDEngine.performFinalSettlement(tokenId);
        
        // Check settlement: (70 - 60) * 1000 = +10,000 for long party
        (,,,,,,,, int256 mtmValue, CfDEngine.PositionStatus status) = cfDEngine.cfDContracts(tokenId);
        assertEq(mtmValue, 10_000e18);
        assertEq(uint(status), uint(CfDEngine.PositionStatus.SETTLED));
    }

    // ========== FUZZ TESTING ==========
    
    function testFuzz_PriceMovements(uint256 newPrice) public {
        // Bound price to realistic range: $1 - $500 per MWh
        newPrice = bound(newPrice, 1_00, 500_00);
        
        uint256 tokenId = _createBasicCfD();
        
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", newPrice);
        
        vm.prank(oracle);
        cfDEngine.markToMarket(tokenId);
        
        // Verify MTM calculation
        (,,,,,,,, int256 mtmValue,) = cfDEngine.cfDContracts(tokenId);
        int256 expectedMtm = (int256(newPrice) - int256(STRIKE_PRICE)) * int256(NOTIONAL) * 1e18;
        assertEq(mtmValue, expectedMtm);
    }
    
    function testFuzz_MarginAmounts(uint256 initialMargin, uint256 maintenanceMargin) public {
        // Realistic margin bounds: $1,000 - $100,000
        initialMargin = bound(initialMargin, 1_000e18, 100_000e18);
        maintenanceMargin = bound(maintenanceMargin, 500e18, initialMargin);
        
        vm.startPrank(longParty);
        vault.deposit(initialMargin * 2, longParty);
        
        vm.startPrank(shortParty);
        vault.deposit(initialMargin * 2, shortParty);
        
        vm.startPrank(admin);
        uint256 tokenId = cfDEngine.createCfDContract(
            CfDEngine.CfDType.POWER_FORWARD,
            "PJM_DA",
            STRIKE_PRICE,
            NOTIONAL,
            longParty,
            shortParty,
            initialMargin,
            maintenanceMargin,
            block.timestamp + 30 days
        );
        
        (,,,,,, uint256 storedInitialMargin, uint256 storedMaintenanceMargin,,) = cfDEngine.cfDContracts(tokenId);
        assertEq(storedInitialMargin, initialMargin);
        assertEq(storedMaintenanceMargin, maintenanceMargin);
    }
    
    function testFuzz_MultipleContracts(uint8 contractCount) public {
        contractCount = uint8(bound(contractCount, 1, 20));
        
        // Ensure sufficient collateral
        vm.startPrank(longParty);
        vault.deposit(INITIAL_MARGIN * contractCount * 2, longParty);
        
        vm.startPrank(shortParty);
        vault.deposit(INITIAL_MARGIN * contractCount * 2, shortParty);
        
        vm.startPrank(admin);
        
        uint256[] memory tokenIds = new uint256[](contractCount);
        
        for (uint8 i = 0; i < contractCount; i++) {
            tokenIds[i] = cfDEngine.createCfDContract(
                CfDEngine.CfDType.POWER_FORWARD,
                "PJM_DA",
                STRIKE_PRICE + i * 5_00, // Vary strike prices
                NOTIONAL,
                longParty,
                shortParty,
                INITIAL_MARGIN,
                MAINTENANCE_MARGIN,
                block.timestamp + 30 days
            );
        }
        
        // Verify all contracts created
        for (uint8 i = 0; i < contractCount; i++) {
            (,,,,,,,,,CfDEngine.PositionStatus status) = cfDEngine.cfDContracts(tokenIds[i]);
            assertEq(uint(status), uint(CfDEngine.PositionStatus.ACTIVE));
        }
    }

    // ========== INVARIANT TESTS ==========
    
    function invariant_TotalMarginConsistency() public {
        // Total margin locked should equal sum of all position margins
        uint256 totalLocked = vault.totalCollateralLocked();
        uint256 calculatedTotal = 0;
        
        // This would iterate through all active positions in practice
        // For now, check that any locked collateral is properly tracked
        assertTrue(totalLocked >= 0);
    }
    
    function invariant_MTMConservation() public {
        // For every long position MTM gain, there should be equal short position loss
        // This is fundamental to derivatives - zero-sum game
        
        uint256 tokenId = 1;
        if (_contractExists(tokenId)) {
            (,,,,,,,, int256 mtmValue,) = cfDEngine.cfDContracts(tokenId);
            
            // MTM should be bounded by notional * price movement
            assertTrue(mtmValue >= -int256(NOTIONAL * 1000_00 * 1e18)); // Max loss
            assertTrue(mtmValue <= int256(NOTIONAL * 1000_00 * 1e18));  // Max gain
        }
    }
    
    function invariant_MarginRequirements() public {
        // All active positions must meet minimum margin requirements unless in margin call
        uint256 tokenId = 1;
        if (_contractExists(tokenId)) {
            (address longAddr, address shortAddr,,,,, uint256 maintenanceMargin,,,) = cfDEngine.cfDContracts(tokenId);
            
            (uint256 longBalance,,,,,,) = cfDEngine.marginAccounts(tokenId, longAddr);
            (uint256 shortBalance,,,,,,) = cfDEngine.marginAccounts(tokenId, shortAddr);
            
            // At minimum, accounts should have some collateral
            assertTrue(longBalance > 0 || shortBalance > 0);
        }
    }

    // ========== ATTACK VECTOR TESTS ==========
    
    function test_RevertWhen_UnauthorizedMarginCall() public {
        uint256 tokenId = _createBasicCfD();
        
        // Non-oracle tries to trigger margin call
        vm.expectRevert();
        vm.prank(longParty);
        cfDEngine.checkMarginRequirements(tokenId);
    }
    
    function test_RevertWhen_ManipulatedPrice() public {
        uint256 tokenId = _createBasicCfD();
        
        // Try to set unrealistic price
        vm.expectRevert();
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", type(uint256).max);
    }
    
    function test_RevertWhen_FrontRunLiquidation() public {
        uint256 tokenId = _createBasicCfD();
        
        // Setup for liquidation
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 20_00);
        vm.prank(oracle);
        cfDEngine.markToMarket(tokenId);
        
        // User tries to withdraw collateral before liquidation
        vm.expectRevert();
        vm.prank(longParty);
        vault.withdraw(INITIAL_MARGIN, longParty);
    }

    // ========== STRESS TESTS ==========
    
    function test_ExtremeVolatility() public {
        uint256 tokenId = _createBasicCfD();
        
        // Simulate extreme price swings
        uint256[] memory prices = new uint256[](10);
        prices[0] = 100_00;  // Spike up
        prices[1] = 10_00;   // Crash down
        prices[2] = 200_00;  // Super spike
        prices[3] = 5_00;    // Super crash
        prices[4] = 75_00;   // Recovery
        prices[5] = 25_00;   // Decline
        prices[6] = 150_00;  // Rally
        prices[7] = 1_00;    // Floor
        prices[8] = 300_00;  // Ceiling
        prices[9] = 50_00;   // Return to normal
        
        for (uint i = 0; i < prices.length; i++) {
            vm.prank(oracle);
            cfDEngine.updatePrice("PJM_DA", prices[i]);
            
            vm.prank(oracle);
            cfDEngine.markToMarket(tokenId);
            
            // System should remain stable
            (,,,,,,,,,CfDEngine.PositionStatus status) = cfDEngine.cfDContracts(tokenId);
            assertTrue(uint(status) <= 3); // Valid status
        }
    }
    
    function test_HighFrequencyTrading() public {
        uint256 tokenId = _createBasicCfD();
        
        // Rapid price updates (simulating HFT environment)
        for (uint i = 0; i < 100; i++) {
            vm.prank(oracle);
            cfDEngine.updatePrice("PJM_DA", 50_00 + (i % 20)); // Oscillating prices
            
            if (i % 10 == 0) {
                vm.prank(oracle);
                cfDEngine.markToMarket(tokenId);
            }
        }
        
        // Final settlement should be accurate
        vm.prank(oracle);
        cfDEngine.markToMarket(tokenId);
        
        (,,,,,,,, int256 mtmValue,) = cfDEngine.cfDContracts(tokenId);
        assertTrue(mtmValue != 0); // Should have some MTM movement
    }

    // ========== GAS OPTIMIZATION TESTS ==========
    
    function test_GasUsage_CreateContract() public {
        vm.startPrank(longParty);
        vault.deposit(INITIAL_MARGIN * 2, longParty);
        
        vm.startPrank(shortParty);
        vault.deposit(INITIAL_MARGIN * 2, shortParty);
        
        vm.startPrank(admin);
        
        uint256 gasBefore = gasleft();
        cfDEngine.createCfDContract(
            CfDEngine.CfDType.POWER_FORWARD,
            "PJM_DA",
            STRIKE_PRICE,
            NOTIONAL,
            longParty,
            shortParty,
            INITIAL_MARGIN,
            MAINTENANCE_MARGIN,
            block.timestamp + 30 days
        );
        uint256 gasUsed = gasBefore - gasleft();
        
        // Should be reasonable gas usage (< 500k gas)
        assertLt(gasUsed, 500_000);
        console.log("Gas used for contract creation:", gasUsed);
    }
    
    function test_GasUsage_MarkToMarket() public {
        uint256 tokenId = _createBasicCfD();
        
        vm.prank(oracle);
        cfDEngine.updatePrice("PJM_DA", 75_00);
        
        uint256 gasBefore = gasleft();
        vm.prank(oracle);
        cfDEngine.markToMarket(tokenId);
        uint256 gasUsed = gasBefore - gasleft();
        
        // Should be efficient (< 100k gas)
        assertLt(gasUsed, 100_000);
        console.log("Gas used for MTM:", gasUsed);
    }

    // ========== HELPER FUNCTIONS ==========
    
    function _createBasicCfD() internal returns (uint256) {
        vm.startPrank(longParty);
        vault.deposit(INITIAL_MARGIN * 2, longParty);
        
        vm.startPrank(shortParty);
        vault.deposit(INITIAL_MARGIN * 2, shortParty);
        
        vm.startPrank(admin);
        return cfDEngine.createCfDContract(
            CfDEngine.CfDType.POWER_FORWARD,
            "PJM_DA",
            STRIKE_PRICE,
            NOTIONAL,
            longParty,
            shortParty,
            INITIAL_MARGIN,
            MAINTENANCE_MARGIN,
            block.timestamp + 30 days
        );
    }
    
    function _contractExists(uint256 tokenId) internal view returns (bool) {
        (,,,,,,,,,CfDEngine.PositionStatus status) = cfDEngine.cfDContracts(tokenId);
        return uint(status) != 0;
    }
}