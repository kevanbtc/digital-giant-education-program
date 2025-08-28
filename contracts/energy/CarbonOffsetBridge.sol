// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "./CarbonAllowance1155.sol";
import "./REC1155.sol";

/**
 * @title CarbonOffsetBridge - Bridge between REC1155 and CarbonAllowance1155
 * @notice Enables bundling of renewable energy certificates with carbon credits
 * @dev Facilitates corporate carbon neutrality claims and ESG compliance
 */
contract CarbonOffsetBridge is 
    Initializable,
    AccessControlUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    // ========== ROLES ==========
    bytes32 public constant BUNDLER_ROLE = keccak256("BUNDLER_ROLE");
    bytes32 public constant OFFSET_VERIFIER_ROLE = keccak256("OFFSET_VERIFIER_ROLE");

    // ========== CONTRACTS ==========
    REC1155 public recContract;
    CarbonAllowance1155 public carbonContract;

    // ========== BUNDLING STRUCTURES ==========
    struct OffsetBundle {
        uint256 bundleId;
        uint256[] recTokenIds;
        uint256[] recAmounts;
        uint256[] carbonTokenIds;
        uint256[] carbonAmounts;
        address beneficiary;        // Who this offset is for
        string purpose;            // "corporate_neutrality", "supply_chain_offset", etc.
        uint256 timestamp;
        bytes ipfsProof;          // IPFS hash of bundling documentation
        bool retired;             // Whether the bundle has been retired
    }

    // ========== EMISSION FACTORS ==========
    struct EmissionFactor {
        uint256 gCO2PerMWh;       // Grams CO2 equivalent per MWh
        bool isActive;
        uint256 lastUpdated;
    }

    // ========== STATE VARIABLES ==========
    mapping(uint256 => OffsetBundle) public bundles;
    uint256 public nextBundleId;
    
    // Regional emission factors for accurate offset calculation
    // region => EmissionFactor
    mapping(bytes32 => EmissionFactor) public emissionFactors;
    
    // Track bundled amounts to prevent double-bundling
    mapping(uint256 => mapping(uint256 => uint256)) public bundledREC;  // recTokenId => bundleId => amount
    mapping(uint256 => mapping(uint256 => uint256)) public bundledCarbon; // carbonTokenId => bundleId => amount
    
    // Corporate offset tracking for ESG reporting
    mapping(address => uint256[]) public corporateBundles;
    mapping(address => uint256) public totalOffsetsRetired; // in tCO2e

    // ========== EVENTS ==========
    event BundleCreated(
        uint256 indexed bundleId,
        address indexed beneficiary,
        uint256 totalRECMWh,
        uint256 totalCarbonTCO2e,
        string purpose
    );
    
    event BundleRetired(
        uint256 indexed bundleId,
        address indexed beneficiary,
        uint256 offsetTCO2e,
        string purpose
    );
    
    event EmissionFactorUpdated(
        bytes32 indexed region,
        uint256 oldFactor,
        uint256 newFactor
    );
    
    event CorporateOffsetClaimed(
        address indexed corporation,
        uint256 indexed bundleId,
        uint256 totalTCO2e,
        string purpose
    );

    // ========== ERRORS ==========
    error InvalidBundle();
    error BundleAlreadyRetired();
    error InsufficientRECBalance();
    error InsufficientCarbonBalance();
    error EmissionFactorNotSet();
    error ArrayLengthMismatch();
    error UnauthorizedBundler();

    // ========== INITIALIZER ==========
    function initialize(
        address _recContract,
        address _carbonContract,
        address admin
    ) public initializer {
        __AccessControl_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        recContract = REC1155(_recContract);
        carbonContract = CarbonAllowance1155(_carbonContract);
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(BUNDLER_ROLE, admin);
        _grantRole(OFFSET_VERIFIER_ROLE, admin);
        
        nextBundleId = 1;
    }

    // ========== BUNDLE CREATION ==========
    /**
     * @dev Create an offset bundle combining RECs with carbon credits
     * @param recTokenIds Array of REC token IDs
     * @param recAmounts Array of REC amounts (MWh)
     * @param carbonTokenIds Array of carbon credit token IDs
     * @param carbonAmounts Array of carbon credit amounts (tCO2e)
     * @param beneficiary Address claiming the offset
     * @param purpose Reason for the offset bundle
     * @param ipfsProof IPFS documentation proving the offset claim
     */
    function createBundle(
        uint256[] memory recTokenIds,
        uint256[] memory recAmounts,
        uint256[] memory carbonTokenIds,
        uint256[] memory carbonAmounts,
        address beneficiary,
        string memory purpose,
        bytes memory ipfsProof
    ) external onlyRole(BUNDLER_ROLE) nonReentrant returns (uint256) {
        // Validate input arrays
        if (recTokenIds.length != recAmounts.length || 
            carbonTokenIds.length != carbonAmounts.length) {
            revert ArrayLengthMismatch();
        }

        uint256 bundleId = nextBundleId++;
        
        // Calculate total offset amounts
        uint256 totalRECMWh = 0;
        uint256 totalCarbonTCO2e = 0;
        
        // Process RECs
        for (uint256 i = 0; i < recTokenIds.length; i++) {
            uint256 tokenId = recTokenIds[i];
            uint256 amount = recAmounts[i];
            
            // Check balance
            if (recContract.balanceOf(msg.sender, tokenId) < amount) {
                revert InsufficientRECBalance();
            }
            
            // Transfer RECs to this contract
            recContract.safeTransferFrom(msg.sender, address(this), tokenId, amount, "");
            
            // Track bundled amount
            bundledREC[tokenId][bundleId] = amount;
            totalRECMWh += amount;
        }
        
        // Process carbon credits
        for (uint256 i = 0; i < carbonTokenIds.length; i++) {
            uint256 tokenId = carbonTokenIds[i];
            uint256 amount = carbonAmounts[i];
            
            // Check balance
            if (carbonContract.balanceOf(msg.sender, tokenId) < amount) {
                revert InsufficientCarbonBalance();
            }
            
            // Transfer carbon credits to this contract
            carbonContract.safeTransferFrom(msg.sender, address(this), tokenId, amount, "");
            
            // Track bundled amount
            bundledCarbon[tokenId][bundleId] = amount;
            totalCarbonTCO2e += amount;
        }
        
        // Create bundle
        bundles[bundleId] = OffsetBundle({
            bundleId: bundleId,
            recTokenIds: recTokenIds,
            recAmounts: recAmounts,
            carbonTokenIds: carbonTokenIds,
            carbonAmounts: carbonAmounts,
            beneficiary: beneficiary,
            purpose: purpose,
            timestamp: block.timestamp,
            ipfsProof: ipfsProof,
            retired: false
        });
        
        // Track corporate bundles
        corporateBundles[beneficiary].push(bundleId);
        
        emit BundleCreated(bundleId, beneficiary, totalRECMWh, totalCarbonTCO2e, purpose);
        
        return bundleId;
    }

    // ========== BUNDLE RETIREMENT ==========
    /**
     * @dev Retire an offset bundle permanently for carbon neutrality claims
     * @param bundleId ID of bundle to retire
     */
    function retireBundle(uint256 bundleId) external nonReentrant {
        OffsetBundle storage bundle = bundles[bundleId];
        
        // Validate bundle
        if (bundle.bundleId == 0) revert InvalidBundle();
        if (bundle.retired) revert BundleAlreadyRetired();
        
        // Only beneficiary or admin can retire
        require(
            msg.sender == bundle.beneficiary || hasRole(DEFAULT_ADMIN_ROLE, msg.sender),
            "Unauthorized to retire bundle"
        );
        
        // Calculate total offset
        uint256 totalOffsetTCO2e = 0;
        
        // Retire RECs (calculate implied emissions offset)
        for (uint256 i = 0; i < bundle.recTokenIds.length; i++) {
            uint256 tokenId = bundle.recTokenIds[i];
            uint256 amount = bundle.recAmounts[i];
            
            // Get REC metadata to determine region
            bytes32 region = recContract.region(tokenId);
            EmissionFactor memory factor = emissionFactors[region];
            
            if (!factor.isActive) revert EmissionFactorNotSet();
            
            // Calculate CO2e offset from REC (MWh * gCO2/MWh / 1,000,000)
            uint256 recOffsetTCO2e = (amount * factor.gCO2PerMWh) / 1e6; // Convert to tonnes
            totalOffsetTCO2e += recOffsetTCO2e;
            
            // Burn/retire REC
            // Note: REC1155 would need a burn function or admin transfer to null address
            // For now, we keep them in this contract as "retired"
        }
        
        // Retire carbon credits
        for (uint256 i = 0; i < bundle.carbonTokenIds.length; i++) {
            uint256 tokenId = bundle.carbonTokenIds[i];
            uint256 amount = bundle.carbonAmounts[i];
            
            totalOffsetTCO2e += amount;
            
            // Retire carbon credits permanently
            carbonContract.retire(tokenId, amount, bundle.purpose, bundle.beneficiary);
        }
        
        // Mark bundle as retired
        bundle.retired = true;
        
        // Update corporate tracking
        totalOffsetsRetired[bundle.beneficiary] += totalOffsetTCO2e;
        
        emit BundleRetired(bundleId, bundle.beneficiary, totalOffsetTCO2e, bundle.purpose);
        emit CorporateOffsetClaimed(bundle.beneficiary, bundleId, totalOffsetTCO2e, bundle.purpose);
    }

    // ========== EMISSION FACTORS MANAGEMENT ==========
    /**
     * @dev Set emission factor for a region
     * @param region Region identifier (e.g., "PJM", "ERCOT", "CAISO")
     * @param gCO2PerMWh Grams CO2 equivalent per MWh for the regional grid
     */
    function setEmissionFactor(
        bytes32 region,
        uint256 gCO2PerMWh
    ) external onlyRole(OFFSET_VERIFIER_ROLE) {
        EmissionFactor storage factor = emissionFactors[region];
        uint256 oldFactor = factor.gCO2PerMWh;
        
        factor.gCO2PerMWh = gCO2PerMWh;
        factor.isActive = true;
        factor.lastUpdated = block.timestamp;
        
        emit EmissionFactorUpdated(region, oldFactor, gCO2PerMWh);
    }

    /**
     * @dev Batch set emission factors for multiple regions
     */
    function batchSetEmissionFactors(
        bytes32[] memory regions,
        uint256[] memory gCO2PerMWh
    ) external onlyRole(OFFSET_VERIFIER_ROLE) {
        require(regions.length == gCO2PerMWh.length, "Array length mismatch");
        
        for (uint256 i = 0; i < regions.length; i++) {
            setEmissionFactor(regions[i], gCO2PerMWh[i]);
        }
    }

    // ========== VIEW FUNCTIONS ==========
    /**
     * @dev Get bundle details
     */
    function getBundle(uint256 bundleId) external view returns (OffsetBundle memory) {
        return bundles[bundleId];
    }

    /**
     * @dev Get corporate bundles for an address
     */
    function getCorporateBundles(address corporation) external view returns (uint256[] memory) {
        return corporateBundles[corporation];
    }

    /**
     * @dev Calculate potential offset from REC amount and region
     */
    function calculateRECOffset(
        bytes32 region,
        uint256 mwhAmount
    ) external view returns (uint256 tCO2eOffset) {
        EmissionFactor memory factor = emissionFactors[region];
        if (!factor.isActive) return 0;
        
        return (mwhAmount * factor.gCO2PerMWh) / 1e6; // Convert to tonnes
    }

    /**
     * @dev Get total bundle offset calculation
     */
    function getBundleOffsetCalculation(uint256 bundleId) 
        external 
        view 
        returns (uint256 recOffsetTCO2e, uint256 carbonOffsetTCO2e, uint256 totalOffsetTCO2e) 
    {
        OffsetBundle memory bundle = bundles[bundleId];
        
        // Calculate REC offsets
        for (uint256 i = 0; i < bundle.recTokenIds.length; i++) {
            bytes32 region = recContract.region(bundle.recTokenIds[i]);
            recOffsetTCO2e += calculateRECOffset(region, bundle.recAmounts[i]);
        }
        
        // Calculate carbon credit offsets
        for (uint256 i = 0; i < bundle.carbonAmounts.length; i++) {
            carbonOffsetTCO2e += bundle.carbonAmounts[i];
        }
        
        totalOffsetTCO2e = recOffsetTCO2e + carbonOffsetTCO2e;
    }

    /**
     * @dev Get corporate ESG metrics
     */
    function getCorporateESGMetrics(address corporation) 
        external 
        view 
        returns (
            uint256 totalBundles,
            uint256 totalRetiredTCO2e,
            uint256 activeBundles
        ) 
    {
        uint256[] memory bundleIds = corporateBundles[corporation];
        totalBundles = bundleIds.length;
        totalRetiredTCO2e = totalOffsetsRetired[corporation];
        
        // Count active bundles
        for (uint256 i = 0; i < bundleIds.length; i++) {
            if (!bundles[bundleIds[i]].retired) {
                activeBundles++;
            }
        }
    }

    // ========== EMERGENCY FUNCTIONS ==========
    /**
     * @dev Emergency unbundle - allows admin to reverse a bundle if needed
     */
    function emergencyUnbundle(uint256 bundleId) external onlyRole(DEFAULT_ADMIN_ROLE) {
        OffsetBundle memory bundle = bundles[bundleId];
        require(bundle.bundleId != 0 && !bundle.retired, "Invalid or retired bundle");
        
        // Return RECs
        for (uint256 i = 0; i < bundle.recTokenIds.length; i++) {
            recContract.safeTransferFrom(
                address(this),
                bundle.beneficiary,
                bundle.recTokenIds[i],
                bundle.recAmounts[i],
                ""
            );
        }
        
        // Return carbon credits
        for (uint256 i = 0; i < bundle.carbonTokenIds.length; i++) {
            carbonContract.safeTransferFrom(
                address(this),
                bundle.beneficiary,
                bundle.carbonTokenIds[i],
                bundle.carbonAmounts[i],
                ""
            );
        }
        
        // Delete bundle
        delete bundles[bundleId];
    }

    // ========== ADMIN FUNCTIONS ==========
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}

    // ========== ERC-1155 RECEIVER ==========
    function onERC1155Received(
        address,
        address,
        uint256,
        uint256,
        bytes memory
    ) public pure returns (bytes4) {
        return this.onERC1155Received.selector;
    }

    function onERC1155BatchReceived(
        address,
        address,
        uint256[] memory,
        uint256[] memory,
        bytes memory
    ) public pure returns (bytes4) {
        return this.onERC1155BatchReceived.selector;
    }

    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}