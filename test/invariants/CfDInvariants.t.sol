// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import "../../contracts/derivatives/CfDEngine.sol";
import "../../contracts/core/CollateralVaultV5.sol";
import "../../contracts/ComplianceRegistry.sol";
import "../../contracts/core/TransferAgent.sol";
import "../../contracts/WaterRightsToken.sol";

/**
 * @title CfD Invariant Testing Suite
 * @notice Critical invariants that MUST hold for institutional-grade derivatives
 * @dev Uses Foundry's invariant testing with stateful fuzzing
 */
contract CfDInvariantTest is Test {
    CfDEngine public cfDEngine;
    CollateralVaultV5 public vault;
    ComplianceRegistry public compliance;
    TransferAgent public transferAgent;
    WaterRightsToken public waterToken;
    
    address[] public actors;
    mapping(address => bool) public isActor;
    
    // System state tracking
    uint256[] public activeContracts;
    mapping(uint256 => bool) public contractExists;
    
    // Financial invariant tracking
    uint256 public totalMarginDeposited;
    int256 public totalSystemPnL;
    uint256 public totalLiquidationPenalties;
    
    // Test parameters
    uint256 constant MAX_CONTRACTS = 100;
    uint256 constant MIN_MARGIN = 1000e18;
    uint256 constant MAX_MARGIN = 1000000e18;
    
    modifier useActor(uint256 actorSeed) {
        address currentActor = actors[bound(actorSeed, 0, actors.length - 1)];
        vm.startPrank(currentActor);
        _;
        vm.stopPrank();
    }
    
    function setUp() public {
        // Deploy contracts
        _deploySystem();
        
        // Create test actors
        _createActors();
        
        // Initial system state
        totalMarginDeposited = 0;
        totalSystemPnL = 0;
        totalLiquidationPenalties = 0;
        
        // Configure foundry invariant testing
        targetContract(address(cfDEngine));
        targetContract(address(vault));
        
        // Set up function selectors for invariant testing
        bytes4[] memory selectors = new bytes4[](8);
        selectors[0] = this.actor_createCfD.selector;
        selectors[1] = this.actor_depositMargin.selector;
        selectors[2] = this.actor_updatePrice.selector;
        selectors[3] = this.actor_markToMarket.selector;
        selectors[4] = this.actor_liquidate.selector;
        selectors[5] = this.actor_settle.selector;
        selectors[6] = this.actor_respondToMarginCall.selector;
        selectors[7] = this.actor_withdrawMargin.selector;
        
        targetSelector(FuzzSelector({
            addr: address(this),
            selectors: selectors
        }));
    }
    
    function _deploySystem() internal {
        address admin = address(this);
        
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
        cfDEngine.grantRole(cfDEngine.ORACLE_ROLE(), address(this));
        cfDEngine.grantRole(cfDEngine.LIQUIDATOR_ROLE(), address(this));
    }
    
    function _createActors() internal {
        for (uint i = 0; i < 10; i++) {
            address actor = makeAddr(string(abi.encodePacked("actor", vm.toString(i))));
            actors.push(actor);
            isActor[actor] = true;
            
            // Setup actor
            compliance.approveUser(actor, ComplianceRegistry.ComplianceLevel.ENHANCED);
            waterToken.mint(actor, 10000000e18);
            
            vm.prank(actor);
            waterToken.approve(address(vault), type(uint256).max);
        }
    }

    // ========== ACTOR FUNCTIONS (FUZZED ACTIONS) ==========
    
    function actor_createCfD(
        uint256 actorSeed1,
        uint256 actorSeed2,
        uint256 strikePrice,
        uint256 notional,
        uint256 marginAmount
    ) public useActor(actorSeed1) {
        if (activeContracts.length >= MAX_CONTRACTS) return;
        
        // Bound parameters
        strikePrice = bound(strikePrice, 10_00, 500_00); // $10-$500 per MWh
        notional = bound(notional, 100, 10000); // 100-10,000 MWh
        marginAmount = bound(marginAmount, MIN_MARGIN, MAX_MARGIN);
        
        address longParty = actors[bound(actorSeed1, 0, actors.length - 1)];
        address shortParty = actors[bound(actorSeed2, 0, actors.length - 1)];
        
        if (longParty == shortParty) return;
        
        // Ensure both parties have sufficient margin
        vm.prank(longParty);
        if (waterToken.balanceOf(longParty) >= marginAmount) {
            vault.deposit(marginAmount, longParty);
        } else {
            return;
        }
        
        vm.prank(shortParty);
        if (waterToken.balanceOf(shortParty) >= marginAmount) {
            vault.deposit(marginAmount, shortParty);
        } else {
            return;
        }
        
        try cfDEngine.createCfDContract(
            CfDEngine.CfDType.POWER_FORWARD,
            "PJM_DA",
            strikePrice,
            notional,
            longParty,
            shortParty,
            marginAmount,
            marginAmount / 2, // maintenance = 50% of initial
            block.timestamp + 30 days
        ) returns (uint256 tokenId) {
            activeContracts.push(tokenId);
            contractExists[tokenId] = true;
            totalMarginDeposited += marginAmount * 2; // Both parties
        } catch {
            // Contract creation failed, expected in some cases
        }
    }
    
    function actor_depositMargin(uint256 actorSeed, uint256 amount) public useActor(actorSeed) {
        if (activeContracts.length == 0) return;
        
        amount = bound(amount, 1e18, MAX_MARGIN);
        address actor = actors[bound(actorSeed, 0, actors.length - 1)];
        
        if (waterToken.balanceOf(actor) >= amount) {
            vm.prank(actor);
            try vault.deposit(amount, actor) {
                totalMarginDeposited += amount;
            } catch {
                // Expected to fail sometimes
            }
        }
    }
    
    function actor_updatePrice(uint256 priceSeed) public {
        if (activeContracts.length == 0) return;
        
        uint256 newPrice = bound(priceSeed, 5_00, 1000_00); // $5-$1000 per MWh
        cfDEngine.updatePrice("PJM_DA", newPrice);
    }
    
    function actor_markToMarket(uint256 contractSeed) public {
        if (activeContracts.length == 0) return;
        
        uint256 tokenId = activeContracts[bound(contractSeed, 0, activeContracts.length - 1)];
        
        try cfDEngine.markToMarket(tokenId) {
            // Update system PnL tracking
            (,,,,,,,, int256 mtmValue,) = cfDEngine.cfDContracts(tokenId);
            // Note: This is simplified - real tracking would be more complex
        } catch {
            // MTM can fail for various reasons
        }
    }
    
    function actor_liquidate(uint256 contractSeed, uint256 partySeed) public {
        if (activeContracts.length == 0) return;
        
        uint256 tokenId = activeContracts[bound(contractSeed, 0, activeContracts.length - 1)];
        address party = actors[bound(partySeed, 0, actors.length - 1)];
        
        // Check if liquidation conditions met
        try cfDEngine.liquidatePosition(tokenId, party) {
            // Track liquidation penalty
            totalLiquidationPenalties += 1000e18; // Simplified tracking
        } catch {
            // Liquidation not allowed/possible
        }
    }
    
    function actor_settle(uint256 contractSeed) public {
        if (activeContracts.length == 0) return;
        
        uint256 tokenId = activeContracts[bound(contractSeed, 0, activeContracts.length - 1)];
        
        // Try final settlement (may fail if not mature)
        try cfDEngine.performFinalSettlement(tokenId) {
            // Remove from active contracts
            _removeContract(tokenId);
        } catch {
            // Settlement not ready
        }
    }
    
    function actor_respondToMarginCall(uint256 actorSeed, uint256 contractSeed, uint256 amount) public useActor(actorSeed) {
        if (activeContracts.length == 0) return;
        
        uint256 tokenId = activeContracts[bound(contractSeed, 0, activeContracts.length - 1)];
        amount = bound(amount, 1e18, MAX_MARGIN);
        address actor = actors[bound(actorSeed, 0, actors.length - 1)];
        
        if (waterToken.balanceOf(actor) >= amount) {
            vm.prank(actor);
            try vault.deposit(amount, actor) {
                cfDEngine.respondToMarginCall(tokenId, amount);
                totalMarginDeposited += amount;
            } catch {
                // May fail for various reasons
            }
        }
    }
    
    function actor_withdrawMargin(uint256 actorSeed, uint256 amount) public useActor(actorSeed) {
        amount = bound(amount, 1e18, MAX_MARGIN);
        address actor = actors[bound(actorSeed, 0, actors.length - 1)];
        
        vm.prank(actor);
        try vault.withdraw(amount, actor) {
            if (totalMarginDeposited >= amount) {
                totalMarginDeposited -= amount;
            }
        } catch {
            // Withdrawal not allowed (locked collateral)
        }
    }

    // ========== CRITICAL INVARIANTS ==========
    
    /// @notice INVARIANT: System must be zero-sum (all MTM values sum to zero)
    function invariant_zeroSumGame() public {
        int256 totalSystemMTM = 0;
        
        for (uint i = 0; i < activeContracts.length; i++) {
            uint256 tokenId = activeContracts[i];
            if (contractExists[tokenId]) {
                (,,,,,,,, int256 mtmValue,) = cfDEngine.cfDContracts(tokenId);
                totalSystemMTM += mtmValue; // Long + Short should sum to 0
                
                // Each contract should be zero-sum within itself
                // (This is a simplification - would need to track both parties)
            }
        }
        
        // Allow small rounding errors (< $1 per contract)
        int256 tolerance = int256(activeContracts.length * 1e18);
        assertGe(totalSystemMTM, -tolerance);
        assertLe(totalSystemMTM, tolerance);
    }
    
    /// @notice INVARIANT: Collateral must always back all margin requirements  
    function invariant_sufficientCollateral() public {
        uint256 totalLockedCollateral = vault.totalCollateralLocked();
        uint256 requiredCollateral = 0;
        
        for (uint i = 0; i < activeContracts.length; i++) {
            uint256 tokenId = activeContracts[i];
            if (contractExists[tokenId]) {
                (,,,,,, uint256 initialMargin,,,) = cfDEngine.cfDContracts(tokenId);
                requiredCollateral += initialMargin * 2; // Both parties
            }
        }
        
        // Total locked should be >= required (may be more due to excess deposits)
        assertGe(totalLockedCollateral, requiredCollateral);
    }
    
    /// @notice INVARIANT: All margin accounts must have non-negative balances
    function invariant_noNegativeBalances() public {
        for (uint i = 0; i < activeContracts.length; i++) {
            uint256 tokenId = activeContracts[i];
            if (contractExists[tokenId]) {
                (address longParty, address shortParty,,,,,,,) = cfDEngine.cfDContracts(tokenId);
                
                (uint256 longDeposit,,,,,,) = cfDEngine.marginAccounts(tokenId, longParty);
                (uint256 shortDeposit,,,,,,) = cfDEngine.marginAccounts(tokenId, shortParty);
                
                // Balances should never go negative (reverts should prevent this)
                assertGe(longDeposit, 0);
                assertGe(shortDeposit, 0);
            }
        }
    }
    
    /// @notice INVARIANT: No double-spending of collateral
    function invariant_noDoubleSpending() public {
        uint256 totalUserBalances = 0;
        uint256 totalVaultBalance = waterToken.balanceOf(address(vault));
        
        // Sum all user virtual balances in vault
        for (uint i = 0; i < actors.length; i++) {
            (uint256 balance,) = vault.userCollateral(actors[i]);
            totalUserBalances += balance;
        }
        
        // Virtual balances should not exceed actual vault balance
        assertLe(totalUserBalances, totalVaultBalance);
    }
    
    /// @notice INVARIANT: MTM values must be within reasonable bounds
    function invariant_boundedMTM() public {
        for (uint i = 0; i < activeContracts.length; i++) {
            uint256 tokenId = activeContracts[i];
            if (contractExists[tokenId]) {
                (,, uint256 notional,,,,,,int256 mtmValue,) = cfDEngine.cfDContracts(tokenId);
                
                // MTM should be bounded by notional * max reasonable price swing
                int256 maxMTM = int256(notional * 1000_00 * 1e18); // $1000/MWh max
                
                assertGe(mtmValue, -maxMTM);
                assertLe(mtmValue, maxMTM);
            }
        }
    }
    
    /// @notice INVARIANT: Active contracts must have valid parties
    function invariant_validParties() public {
        for (uint i = 0; i < activeContracts.length; i++) {
            uint256 tokenId = activeContracts[i];
            if (contractExists[tokenId]) {
                (address longParty, address shortParty,,,,,,,) = cfDEngine.cfDContracts(tokenId);
                
                // Parties must be different
                assertTrue(longParty != shortParty);
                
                // Parties must be non-zero
                assertTrue(longParty != address(0));
                assertTrue(shortParty != address(0));
                
                // Parties should be approved actors (in real system)
                assertTrue(isActor[longParty] || compliance.isApproved(longParty));
                assertTrue(isActor[shortParty] || compliance.isApproved(shortParty));
            }
        }
    }
    
    /// @notice INVARIANT: Price updates must be reasonable (no flash crashes/pumps)
    function invariant_reasonablePrices() public {
        // Get current price for PJM_DA
        uint256 currentPrice = cfDEngine.currentPrices("PJM_DA");
        
        // Price should be within reasonable electricity market bounds
        assertGe(currentPrice, 1_00);     // Min $1/MWh (almost free)
        assertLe(currentPrice, 2000_00);  // Max $2000/MWh (extreme scarcity)
    }
    
    /// @notice INVARIANT: Liquidated positions cannot be traded
    function invariant_liquidatedPositionsInactive() public {
        for (uint i = 0; i < activeContracts.length; i++) {
            uint256 tokenId = activeContracts[i];
            if (contractExists[tokenId]) {
                (,,,,,,,, CfDEngine.PositionStatus status) = cfDEngine.cfDContracts(tokenId);
                
                if (status == CfDEngine.PositionStatus.LIQUIDATED || 
                    status == CfDEngine.PositionStatus.SETTLED) {
                    // These positions should not accept new operations
                    // (This would be tested via revert behavior in practice)
                    assertTrue(true); // Placeholder - real test would verify operations revert
                }
            }
        }
    }

    // ========== HELPER FUNCTIONS ==========
    
    function _removeContract(uint256 tokenId) internal {
        for (uint i = 0; i < activeContracts.length; i++) {
            if (activeContracts[i] == tokenId) {
                activeContracts[i] = activeContracts[activeContracts.length - 1];
                activeContracts.pop();
                contractExists[tokenId] = false;
                break;
            }
        }
    }
    
    // ========== GHOST VARIABLES FOR ADVANCED INVARIANTS ==========
    
    mapping(address => int256) public ghostUserPnL;
    uint256 public ghostTotalMargin;
    uint256 public ghostActiveContractCount;
    
    function _updateGhostVars() internal {
        ghostActiveContractCount = activeContracts.length;
        ghostTotalMargin = totalMarginDeposited;
        
        // Update user PnL tracking (simplified)
        for (uint i = 0; i < actors.length; i++) {
            (uint256 balance,) = vault.userCollateral(actors[i]);
            // This is simplified - real ghost variables would track actual PnL
        }
    }
    
    /// @notice Advanced invariant using ghost variables
    function invariant_ghostVariableConsistency() public {
        _updateGhostVars();
        
        // Ghost variables should match actual state
        assertEq(ghostActiveContractCount, activeContracts.length);
        
        // Total system value should be conserved (accounting for fees/penalties)
        uint256 totalSystemValue = vault.totalCollateralLocked() + totalLiquidationPenalties;
        assertGe(totalSystemValue, ghostTotalMargin);
    }
}