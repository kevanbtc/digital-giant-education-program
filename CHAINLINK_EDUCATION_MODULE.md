# 🔗 Chainlink Smart Contracts - Complete Education Module
**Digital Giant x MOG Sovereign Domains Education Program**

---

## 🎯 Learning Objectives

By the end of this module, students will:
1. **Identify** the 8 main categories of Chainlink smart contracts and their purposes
2. **Recognize** real-world contract addresses and their functions on Ethereum mainnet  
3. **Explain** how developers integrate Chainlink services into DeFi, NFTs, gaming, and RWA systems
4. **Demonstrate** practical usage of price feeds, VRF randomness, and automation systems

---

## 📚 Module Content

### **1. 🔑 LINK Token**
**Definition:** The ERC-677 utility token (ERC-20 with `transferAndCall`) powering the Chainlink ecosystem.

**Key Contract:**
- `LinkToken.sol` - **Mainnet:** `0x514910771AF9Ca656af840dff83E8264EcF986CA`

**Use Cases:**
- Pay Chainlink node operators for data delivery
- Fund oracle requests and premium services
- Stake for network security and earn rewards

**Code Example:**
```solidity
import "@chainlink/contracts/src/v0.8/token/ERC677/LinkToken.sol";

// Transfer LINK and call function in one transaction
linkToken.transferAndCall(oracle, payment, requestData);
```

---

### **2. 🛰️ Core Oracle Contracts**
**Definition:** Foundation infrastructure for Chainlink's request-response model connecting smart contracts to external APIs.

**Key Contracts:**
- `ChainlinkOracle.sol` - Processes job requests from smart contracts
- `Operator.sol` - Flexible oracle supporting multiple jobs per node  
- `OracleFactory.sol` - Deploys and registers new oracle instances

**Use Cases:**
- Connect to weather APIs for crop insurance
- Fetch sports scores for prediction markets
- Get IoT sensor data for supply chain tracking

**Code Example:**
```solidity
import "@chainlink/contracts/src/v0.8/ChainlinkClient.sol";

contract MyContract is ChainlinkClient {
    using Chainlink for Chainlink.Request;
    
    function requestData() external {
        Chainlink.Request memory request = buildChainlinkRequest(jobId, address(this), this.fulfill.selector);
        request.add("get", "https://api.example.com/data");
        sendChainlinkRequest(request, payment);
    }
}
```

---

### **3. 📊 Price Feeds (Data Feeds)**  
**Definition:** Decentralized aggregators delivering secure, tamper-resistant market data from multiple sources.

**Key Contracts:**
- `AggregatorProxy.sol` - Always points to latest feed implementation
- `AggregatorV3Interface.sol` - Standard interface for reading price data
- `AccessControlledAggregator.sol` - Permissioned variant for private feeds

**Mainnet Examples:**
- **ETH/USD:** `0x5f4ec3df9cbd43714fe2740f5e3616155c5b8419`
- **BTC/USD:** `0xf4030086522a5beea4988f8ca5b36dbc97bee88c`
- **LINK/USD:** `0x2c1d072e956AFFC0D435Cb7AC38EF18d24d9127c`

**Use Cases:**
- Collateral valuation in Aave, Compound lending protocols
- Price discovery for Synthetix synthetic assets
- Liquidation triggers in leveraged trading platforms
- **Water Rights Valuation** in .hydro platform tokenization

**Code Example:**
```solidity
import "@chainlink/contracts/src/v0.8/interfaces/AggregatorV3Interface.sol";

contract PriceConsumer {
    AggregatorV3Interface internal priceFeed;
    
    constructor() {
        priceFeed = AggregatorV3Interface(0x5f4ec3df9cbd43714fe2740f5e3616155c5b8419); // ETH/USD
    }
    
    function getLatestPrice() public view returns (int) {
        (, int price,,,) = priceFeed.latestRoundData();
        return price; // Returns price with 8 decimals
    }
}
```

---

### **4. 🎲 Verifiable Random Function (VRF)**
**Definition:** Provides cryptographically secure, verifiable randomness on-chain using mathematical proofs.

**Key Contracts:**
- `VRFCoordinator.sol` - Verifies randomness proofs and delivers results
- `VRFConsumerBase.sol` - Helper contract for requesting random numbers
- `VRFV2Wrapper.sol` - Subscription-based VRF with simplified integration

**Mainnet Examples:**
- **VRF V2 Coordinator:** `0x271682DEB8C4E0901D1a1550aD2e64D568E69909`
- **VRF V2 Wrapper:** `0x5A861794B927983406fCE760403E4019B5a96Ec4`

**Use Cases:**
- Fair randomness for gaming (Axie Infinity battles)
- NFT trait generation and reveal mechanics
- Lottery and gambling applications
- DAO governance proposal randomization

**Code Example:**
```solidity
import "@chainlink/contracts/src/v0.8/VRFConsumerBase.sol";

contract RandomNumberConsumer is VRFConsumerBase {
    bytes32 internal keyHash;
    uint256 internal fee;
    uint256 public randomResult;
    
    constructor() VRFConsumerBase(vrfCoordinator, linkToken) {
        keyHash = 0xAA77729D3466CA35AE8D28B3BBAC7CC36A5031EFDC430821C02BC31A238AF445;
        fee = 2 * 10**18; // 2 LINK
    }
    
    function requestRandomness() public returns (bytes32 requestId) {
        return requestRandomness(keyHash, fee);
    }
    
    function fulfillRandomness(bytes32 requestId, uint256 randomness) internal override {
        randomResult = randomness;
    }
}
```

---

### **5. ⚙️ Automation (Keepers)**
**Definition:** Decentralized automation network that triggers smart contract functions based on time or conditions.

**Key Contracts:**
- `KeeperRegistry.sol` - Tracks and executes registered automation jobs
- `KeeperRegistrar.sol` - Handles job registration and management
- `UpkeepTranscoder.sol` - Migrates and upgrades registry logic

**Mainnet Examples:**
- **Keeper Registry 2.0:** `0x7b3EC232b08BD7b4b3305BE0C044D907B2DF960B`
- **Keeper Registrar 2.0:** `0xDb8e8e2ccb5C033938736aa89Fe4fa1eDfD15a1d`

**Use Cases:**  
- Automate token rebasing (Ampleforth)
- Harvest yield farming rewards automatically  
- Trigger liquidations in lending protocols
- **Water Rights Domain Renewals** in .hydro platform

**Code Example:**
```solidity
import "@chainlink/contracts/src/v0.8/interfaces/KeeperCompatibleInterface.sol";

contract MyKeeper is KeeperCompatibleInterface {
    uint256 public lastTimeStamp;
    uint256 public interval = 86400; // 24 hours
    
    function checkUpkeep(bytes calldata) external view override returns (bool upkeepNeeded, bytes memory) {
        upkeepNeeded = (block.timestamp - lastTimeStamp) > interval;
    }
    
    function performUpkeep(bytes calldata) external override {
        lastTimeStamp = block.timestamp;
        // Perform your automation logic here
    }
}
```

---

### **6. 🌉 Cross-Chain Interoperability Protocol (CCIP)**
**Definition:** Secure cross-chain messaging and token transfer infrastructure with built-in security features.

**Key Contracts:**
- `Router.sol` - Entry point for all cross-chain messages and transfers
- `OnRamp.sol` / `OffRamp.sol` - Manage outgoing and incoming cross-chain requests
- `CommitStore.sol` - Stores cryptographic commitments for message verification
- `TokenPool.sol` - Manages liquidity pools for bridged tokens

**Mainnet Examples:**
- **CCIP Router (Ethereum):** `0xE282E0e8c98fa4cA18A220cf9A922a1E7Ff49C3F`
- **CCIP Router (Polygon):** `0x849c5ED5a80F5B408Dd4969b78c2C8fdf0565Bfe`

**Use Cases:**
- Cross-chain DeFi (move USDC between Ethereum ↔ Avalanche)
- Multi-chain NFT collections and gaming assets
- **Water Rights Transfers** between different blockchain networks
- Cross-chain governance and DAO operations

**Code Example:**
```solidity
import "@chainlink/contracts-ccip/src/v0.8/ccip/interfaces/IRouterClient.sol";
import "@chainlink/contracts-ccip/src/v0.8/ccip/libraries/Client.sol";

contract CrossChainSender {
    IRouterClient private router;
    
    function sendMessage(uint64 destinationChain, address receiver, string memory message) external {
        Client.EVM2AnyMessage memory evm2AnyMessage = Client.EVM2AnyMessage({
            receiver: abi.encode(receiver),
            data: abi.encode(message),
            tokenAmounts: new Client.EVMTokenAmount[](0),
            extraArgs: "",
            feeToken: address(0) // Pay in native token
        });
        
        router.ccipSend(destinationChain, evm2AnyMessage);
    }
}
```

---

### **7. 🛡️ Staking & Security**
**Definition:** LINK staking system that allows token holders to secure Chainlink services and earn rewards.

**Key Contracts:**
- `ChainlinkStaking.sol` - Main staking pool contract
- `StakingPoolLib.sol` - Manages stake balances, rewards, and slashing
- `RewardVault.sol` - Distributes staking rewards to participants

**Mainnet Examples:**
- **Staking Pool v0.1:** `0x0b9d5D9136855f6F5D86cb0508FDE94f6dF02D9f`

**Use Cases:**
- Stake LINK to earn yield while securing oracle feeds
- Provide additional security guarantees for high-value applications  
- Participate in network governance through stake-weighted voting

**Code Example:**
```solidity
interface IStaking {
    function stake(uint256 amount) external;
    function unstake(uint256 amount) external;
    function getStake(address staker) external view returns (uint256);
    function getReward(address staker) external view returns (uint256);
}
```

---

### **8. 🧩 Utilities & Network Tools**
**Definition:** Supporting infrastructure for improved usability, discoverability, and monitoring.

**Key Contracts:**
- `ENSResolver.sol` - Resolves ENS domain names to contract addresses
- `Registry.sol` - Central registry of Chainlink nodes and operators
- `Flags.sol` - Global flags for network status (emergency stops, upgrades)

**Use Cases:**
- Resolve human-readable names for oracle contracts
- Discover available data feeds and services
- Monitor network health and status

---

## 📖 Glossary

**Aggregator:** Smart contract that collects data from multiple oracles and delivers a median/consensus value.

**Coordinator:** Specialized contract (like VRFCoordinator) that validates and processes oracle service requests.

**Oracle:** Middleware service that connects blockchains to external data sources and APIs.

**Upkeep:** Scheduled or conditional automation task executed by Chainlink Keepers.

**CCIP:** Cross-Chain Interoperability Protocol - Chainlink's secure cross-chain communication standard.

**Job Specification:** Configuration that defines what data an oracle should fetch and how to process it.

**Proof of Reserve (PoR):** System for verifying that off-chain assets backing on-chain tokens actually exist.

---

## 🎯 Hands-On Lab: Building with Chainlink

### **Lab 1: Price Feed Integration**
Create a water rights valuation contract using Chainlink price feeds:

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.7;

import "@chainlink/contracts/src/v0.8/interfaces/AggregatorV3Interface.sol";

contract WaterRightsValuation {
    AggregatorV3Interface internal ethPriceFeed;
    
    mapping(string => uint256) public waterRightsPrices; // domain => USD price
    
    constructor() {
        ethPriceFeed = AggregatorV3Interface(0x5f4ec3df9cbd43714fe2740f5e3616155c5b8619); // ETH/USD
    }
    
    function getWaterRightsValueInETH(string memory domain) public view returns (uint256) {
        uint256 usdPrice = waterRightsPrices[domain];
        (, int ethPrice,,,) = ethPriceFeed.latestRoundData();
        
        return (usdPrice * 1e18) / uint256(ethPrice); // Convert to ETH with 18 decimals
    }
}
```

### **Lab 2: VRF for Fair Domain Auctions**
Implement fair domain auctions using verifiable randomness:

```solidity
contract FairDomainAuction is VRFConsumerBase {
    struct Auction {
        address[] bidders;
        uint256[] bids;
        bool resolved;
        address winner;
    }
    
    mapping(string => Auction) public auctions;
    mapping(bytes32 => string) public requestToAuction;
    
    function resolveAuction(string memory domain) public {
        require(auctions[domain].bidders.length > 0, "No bidders");
        bytes32 requestId = requestRandomness(keyHash, fee);
        requestToAuction[requestId] = domain;
    }
    
    function fulfillRandomness(bytes32 requestId, uint256 randomness) internal override {
        string memory domain = requestToAuction[requestId];
        Auction storage auction = auctions[domain];
        
        uint256 winnerIndex = randomness % auction.bidders.length;
        auction.winner = auction.bidders[winnerIndex];
        auction.resolved = true;
    }
}
```

### **Lab 3: Automated Domain Renewals**  
Set up Chainlink Automation for domain renewal reminders:

```solidity
contract AutoRenewalKeeper is KeeperCompatibleInterface {
    struct Domain {
        address owner;
        uint256 expiryTime;
        bool renewalEnabled;
    }
    
    mapping(string => Domain) public domains;
    string[] public domainList;
    
    function checkUpkeep(bytes calldata) external view override returns (bool upkeepNeeded, bytes memory performData) {
        string[] memory expiringSoon = new string[](domainList.length);
        uint256 count = 0;
        
        for (uint256 i = 0; i < domainList.length; i++) {
            Domain memory domain = domains[domainList[i]];
            if (domain.renewalEnabled && domain.expiryTime - block.timestamp < 7 days) {
                expiringSoon[count] = domainList[i];
                count++;
            }
        }
        
        upkeepNeeded = count > 0;
        performData = abi.encode(expiringSoon, count);
    }
    
    function performUpkeep(bytes calldata performData) external override {
        (string[] memory expiring, uint256 count) = abi.decode(performData, (string[], uint256));
        
        for (uint256 i = 0; i < count; i++) {
            // Send renewal notification or auto-renew
            emit RenewalReminder(expiring[i], domains[expiring[i]].owner);
        }
    }
}
```

---

## ✅ Learning Assessment

### **Knowledge Check Questions:**

1. **What is the LINK token used for in the Chainlink ecosystem?**
   - A) Only for staking
   - B) Paying oracles and funding requests
   - C) Just for governance voting
   - D) Cross-chain bridging only

2. **Which contract interface should you use to read price feed data?**
   - A) `VRFConsumerBase`
   - B) `AggregatorV3Interface`  
   - C) `KeeperCompatibleInterface`
   - D) `ChainlinkClient`

3. **What makes Chainlink VRF randomness secure?**
   - A) It's generated off-chain
   - B) Uses cryptographic proofs
   - C) Multiple random sources
   - D) Time-based entropy

4. **Which Chainlink service would you use for automated domain renewals?**
   - A) Price Feeds
   - B) VRF
   - C) Automation (Keepers)
   - D) CCIP

### **Practical Exercises:**

1. **Deploy a price feed consumer contract** on a testnet and read ETH/USD price
2. **Request verifiable randomness** using VRF v2 and log the result  
3. **Register an automation job** that triggers a function every 24 hours
4. **Send a cross-chain message** using CCIP between testnets

---

## 🔗 Additional Resources

**Official Documentation:**
- [Chainlink Docs](https://docs.chain.link/)
- [Smart Contract Reference](https://docs.chain.link/docs/smart-contract-overview/)

**Code Examples:**
- [GitHub: Chainlink Smart Contracts](https://github.com/smartcontractkit/chainlink)
- [Chainlink Tutorials](https://blog.chain.link/tag/tutorial/)

**Network Information:**
- [Data Feeds Directory](https://data.chain.link/)
- [VRF v2 Documentation](https://docs.chain.link/vrf/v2/introduction)
- [Automation Registry](https://automation.chain.link/)
- [CCIP Supported Networks](https://docs.chain.link/ccip/supported-networks)

---

**🌊 This module is part of the Digital Giant x MOG Sovereign Domains education program, designed to prepare developers for building enterprise-grade RWA tokenization systems using Chainlink infrastructure.**