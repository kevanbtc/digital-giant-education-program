// Hardhat tasks for Hydro Platform deployment and management
import { task } from "hardhat/config";
import { ethers } from "hardhat";

// Register a domain task
task("hydro:register", "Register a water rights domain")
  .addParam("name", "Domain name to register")
  .addParam("type", "Water rights type (0-5)", "0")
  .addParam("allocation", "Daily allocation in GPD", "10000")
  .addOptionalParam("compliance", "Compliance hash", "0x0000000000000000000000000000000000000000000000000000000000000000")
  .setAction(async ({ name, type, allocation, compliance }, hre) => {
    const HydroTLD = await ethers.getContractFactory("HydroTLD_Hardened");
    const hydro = await HydroTLD.attach(process.env.NEXT_PUBLIC_HYDRO_TLD_ADDRESS);
    
    // Get tier pricing
    const tierInfo = await hydro.getTierInfo(parseInt(type));
    console.log(`Registering ${name} as tier ${type} (${tierInfo.price} wei)`);
    
    const tx = await hydro.registerDomain(
      name,
      parseInt(type),
      parseInt(allocation),
      compliance,
      { value: tierInfo.price }
    );
    
    const receipt = await tx.wait();
    console.log("Domain registered! Tx:", receipt.hash);
    
    // Get domain info
    const domainInfo = await hydro.getDomainInfo(name);
    console.log("Vault TBA:", domainInfo.vaultTBA);
  });

// Renew domain task
task("hydro:renew", "Renew domain registration")
  .addParam("name", "Domain name to renew")
  .setAction(async ({ name }, hre) => {
    const HydroTLD = await ethers.getContractFactory("HydroTLD_Hardened");
    const hydro = await HydroTLD.attach(process.env.NEXT_PUBLIC_HYDRO_TLD_ADDRESS);
    
    const domainInfo = await hydro.getDomainInfo(name);
    const tierInfo = await hydro.getTierInfo(domainInfo.tier);
    
    console.log(`Renewing ${name} for ${tierInfo.price} wei`);
    
    const tx = await hydro.renewDomain(name, { value: tierInfo.price });
    const receipt = await tx.wait();
    
    console.log("Domain renewed! Tx:", receipt.hash);
    
    const updatedInfo = await hydro.getDomainInfo(name);
    console.log("New expiry:", new Date(updatedInfo.expires * 1000));
  });

// Update valuation task
task("hydro:valuate", "Update domain valuation")
  .addParam("name", "Domain name")
  .addParam("value", "USD value in wei")
  .setAction(async ({ name, value }, hre) => {
    const HydroValuations = await ethers.getContractFactory("HydroValuations");
    const valuations = await HydroValuations.attach(process.env.HYDRO_VALUATIONS_ADDRESS);
    
    const namehash = ethers.keccak256(ethers.toUtf8Bytes(name));
    
    const tx = await valuations.updateValuation(
      namehash,
      ethers.parseEther(value),
      85, // 85% confidence
      ethers.keccak256(ethers.toUtf8Bytes("comparable_sales,dcf_model"))
    );
    
    const receipt = await tx.wait();
    console.log("Valuation updated! Tx:", receipt.hash);
  });

// KYC approval task
task("hydro:kyc", "Approve KYC for user")
  .addParam("user", "User address")
  .addParam("level", "Compliance level (0=BASIC, 1=ENHANCED, 2=INSTITUTIONAL)")
  .addParam("risk", "Risk rating", "LOW")
  .setAction(async ({ user, level, risk }, hre) => {
    const HydroCompliance = await ethers.getContractFactory("HydroCompliance");
    const compliance = await HydroCompliance.attach(process.env.HYDRO_COMPLIANCE_ADDRESS);
    
    const tx = await compliance.approveKyc(user, parseInt(level), risk);
    const receipt = await tx.wait();
    
    console.log("KYC approved! Tx:", receipt.hash);
    
    const kycStatus = await compliance.getKycStatus(user);
    console.log("KYC Status:", kycStatus);
  });

// Sanctions check task  
task("hydro:sanctions", "Update sanctions check")
  .addParam("user", "User address")
  .addParam("clean", "Is clean (true/false)", "true")
  .setAction(async ({ user, clean }, hre) => {
    const HydroCompliance = await ethers.getContractFactory("HydroCompliance");
    const compliance = await HydroCompliance.attach(process.env.HYDRO_COMPLIANCE_ADDRESS);
    
    const isClean = clean === "true";
    const checksum = ethers.keccak256(ethers.toUtf8Bytes(`sanctions_check_${Date.now()}`));
    
    const tx = await compliance.updateSanctionsCheck(
      user,
      isClean,
      checksum,
      isClean ? "CLEAR" : "FLAGGED"
    );
    
    const receipt = await tx.wait();
    console.log("Sanctions check updated! Tx:", receipt.hash);
  });

// Deploy full system task
task("hydro:deploy", "Deploy full Hydro system")
  .addOptionalParam("verify", "Verify contracts on explorer", "false")
  .setAction(async ({ verify }, hre) => {
    const [deployer] = await ethers.getSigners();
    console.log("Deploying with account:", deployer.address);
    
    // Deploy HydroCompliance
    console.log("Deploying HydroCompliance...");
    const HydroCompliance = await ethers.getContractFactory("HydroCompliance");
    const compliance = await HydroCompliance.deploy(deployer.address);
    await compliance.waitForDeployment();
    console.log("HydroCompliance deployed to:", await compliance.getAddress());
    
    // Deploy HydroValuations  
    console.log("Deploying HydroValuations...");
    const HydroValuations = await ethers.getContractFactory("HydroValuations");
    const valuations = await HydroValuations.deploy(deployer.address);
    await valuations.waitForDeployment();
    console.log("HydroValuations deployed to:", await valuations.getAddress());
    
    // Deploy HydroTLD_Hardened
    console.log("Deploying HydroTLD_Hardened...");
    const HydroTLD = await ethers.getContractFactory("HydroTLD_Hardened");
    const hydro = await HydroTLD.deploy(deployer.address);
    await hydro.waitForDeployment();
    console.log("HydroTLD_Hardened deployed to:", await hydro.getAddress());
    
    // Set up integrations
    console.log("Setting up integrations...");
    await hydro.setCompliance(await compliance.getAddress());
    await hydro.setOracle(await valuations.getAddress());
    await valuations.setOracleAuthorization(deployer.address, true);
    
    // Verify contracts if requested
    if (verify === "true") {
      console.log("Verifying contracts...");
      
      try {
        await hre.run("verify:verify", {
          address: await compliance.getAddress(),
          constructorArguments: [deployer.address]
        });
      } catch (e) {
        console.log("Compliance verification failed:", e.message);
      }
      
      try {
        await hre.run("verify:verify", {
          address: await valuations.getAddress(),
          constructorArguments: [deployer.address]
        });
      } catch (e) {
        console.log("Valuations verification failed:", e.message);
      }
      
      try {
        await hre.run("verify:verify", {
          address: await hydro.getAddress(),
          constructorArguments: [deployer.address]
        });
      } catch (e) {
        console.log("HydroTLD verification failed:", e.message);
      }
    }
    
    console.log("\n🌊 Hydro Platform Deployment Complete!");
    console.log("=====================================");
    console.log("HydroCompliance:", await compliance.getAddress());
    console.log("HydroValuations:", await valuations.getAddress());
    console.log("HydroTLD_Hardened:", await hydro.getAddress());
    console.log("\nUpdate your .env file with these addresses:");
    console.log(`NEXT_PUBLIC_HYDRO_TLD_ADDRESS=${await hydro.getAddress()}`);
    console.log(`HYDRO_COMPLIANCE_ADDRESS=${await compliance.getAddress()}`);
    console.log(`HYDRO_VALUATIONS_ADDRESS=${await valuations.getAddress()}`);
  });

// Domain info task
task("hydro:info", "Get domain information")
  .addParam("name", "Domain name")
  .setAction(async ({ name }, hre) => {
    const HydroTLD = await ethers.getContractFactory("HydroTLD_Hardened");
    const hydro = await HydroTLD.attach(process.env.NEXT_PUBLIC_HYDRO_TLD_ADDRESS);
    
    try {
      const info = await hydro.getDomainInfo(name);
      console.log("\n🌊 Domain Information:");
      console.log("====================");
      console.log("Name:", name);
      console.log("Registrant:", info.registrant);
      console.log("Vault TBA:", info.vaultTBA);
      console.log("Rights Type:", info.rightsType);
      console.log("Daily Allocation (GPD):", info.dailyAllocationGPD.toString());
      console.log("Expires:", new Date(info.expires * 1000));
      console.log("Tier:", info.tier);
      console.log("AI Assistant:", info.aiAssistantEnabled ? "Enabled" : "Disabled");
      console.log("Facility Value:", ethers.formatEther(info.facilityValue));
      console.log("Last Valuation:", ethers.formatEther(info.lastValuation));
      console.log("Valuation Time:", new Date(info.lastValuationTime * 1000));
    } catch (error) {
      console.log("Domain not found or error:", error.message);
    }
  });

// System status task
task("hydro:status", "Check system status")
  .setAction(async (_, hre) => {
    const HydroTLD = await ethers.getContractFactory("HydroTLD_Hardened");
    const HydroValuations = await ethers.getContractFactory("HydroValuations");
    
    const hydro = await HydroTLD.attach(process.env.NEXT_PUBLIC_HYDRO_TLD_ADDRESS);
    const valuations = await HydroValuations.attach(process.env.HYDRO_VALUATIONS_ADDRESS);
    
    console.log("\n🌊 Hydro Platform Status:");
    console.log("=========================");
    
    // Check if contracts are paused
    try {
      const isPaused = await hydro.paused();
      console.log("HydroTLD Paused:", isPaused ? "⚠️  YES" : "✅ NO");
    } catch (e) {
      console.log("HydroTLD Status: ❌ Error checking");
    }
    
    // Check valuations system
    try {
      const isHealthy = await valuations.heartbeat();
      console.log("Valuations System:", isHealthy ? "✅ Healthy" : "⚠️  Issues");
    } catch (e) {
      console.log("Valuations System: ❌ Error checking");
    }
    
    // Get tier info
    console.log("\nTier Pricing:");
    for (let i = 0; i < 6; i++) {
      try {
        const tierInfo = await hydro.getTierInfo(i);
        const typeNames = ["Research", "Distribution", "Treatment", "Groundwater", "Surface", "Spring"];
        console.log(`  ${typeNames[i]}: ${ethers.formatEther(tierInfo.price)} ETH (KYC: ${tierInfo.kycRequired ? "Required" : "Optional"})`);
      } catch (e) {
        console.log(`  Tier ${i}: Error`);
      }
    }
    
    console.log("\nSystem ready for production! 🚀");
  });

// CID anchor helper task
task("hydro:anchor", "Generate IPFS CID anchor")
  .addParam("file", "File path to anchor")
  .setAction(async ({ file }, hre) => {
    const fs = await import('fs');
    const crypto = await import('crypto');
    
    try {
      const content = fs.readFileSync(file);
      const sha = crypto.createHash("sha256").update(content).digest("hex");
      
      console.log(JSON.stringify({
        file: file,
        sha256: sha,
        timestamp: new Date().toISOString(),
        size: content.length
      }, null, 2));
      
      console.log("\n💡 Next steps:");
      console.log("1. Pin this file to IPFS via Pinata");
      console.log("2. Use the CID+SHA in your compliance hash");
      console.log("3. Store the hash in the domain record");
    } catch (error) {
      console.error("Error processing file:", error.message);
    }
  });

export default {};