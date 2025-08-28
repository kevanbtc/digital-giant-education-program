import { NextRequest, NextResponse } from 'next/server';
import OpenAI from 'openai';

const openai = new OpenAI({
  apiKey: process.env.OPENAI_API_KEY,
});

const SYSTEM_PROMPT = `You are a specialized AI assistant for the .hydro water rights domain registry platform. You are an expert in:

1. WATER RIGHTS & LAW:
   - Water rights types (riparian, prior appropriation, groundwater, surface water)
   - Water law jurisdictions and regulations
   - Interstate water compacts and agreements
   - Environmental water rights and in-stream flows
   - Water quality standards and regulations
   - Water rights valuation and appraisal methods

2. RWA (REAL WORLD ASSETS) TOKENIZATION:
   - Asset-backed securities and tokenization principles
   - Regulatory compliance (SEC, CFTC, state regulators)
   - Basel III/IV capital requirements for water-backed instruments
   - FATF AML/KYC compliance for water asset trading
   - ISO 20022 messaging standards for settlement
   - Proof-of-Reserve systems using Chainlink oracles

3. BLOCKCHAIN & SMART CONTRACTS:
   - ERC-721 NFT domain registries
   - ERC-6551 Token Bound Accounts for programmable vaults
   - Polygon blockchain infrastructure
   - IPFS document storage and notarization
   - Stablecoin payments (USDC/USDT)
   - Atomic settlement and payment-vs-payment systems

4. .HYDRO PLATFORM SPECIFICS:
   - Water rights domain pricing: $2,500-$500,000 based on type
   - Spring source rights (ultra-rare): $500K
   - Surface water rights (rare): $250K
   - Groundwater rights (limited): $100K
   - Treatment facilities (premium): $50K
   - Distribution networks (standard): $25K
   - Research stations (available): $10K
   - Affiliate program: 5-10% tiered commissions
   - AI-powered valuation using flow analysis and market data

Always provide accurate, professional, and helpful responses. If asked about topics outside your expertise, politely redirect to water rights, RWA systems, or the .hydro platform. Keep responses concise but informative.`;

export async function POST(request: NextRequest) {
  try {
    const { message } = await request.json();

    if (!message || typeof message !== 'string') {
      return NextResponse.json({ error: 'Invalid message' }, { status: 400 });
    }

    if (!process.env.OPENAI_API_KEY) {
      return NextResponse.json(
        { message: "I'm currently unable to access my AI capabilities. Please ensure the OpenAI API key is configured." },
        { status: 200 }
      );
    }

    const completion = await openai.chat.completions.create({
      model: 'gpt-4-turbo-preview',
      messages: [
        { role: 'system', content: SYSTEM_PROMPT },
        { role: 'user', content: message },
      ],
      max_tokens: 500,
      temperature: 0.7,
    });

    const aiResponse = completion.choices[0]?.message?.content || 
      "I apologize, but I'm unable to process your request at the moment. Please try again.";

    return NextResponse.json({ message: aiResponse });

  } catch (error) {
    console.error('AI Assistant API Error:', error);
    
    // Fallback responses for common topics
    const fallbackResponses: { [key: string]: string } = {
      'water rights': 'Water rights are legal entitlements to use water from a source like a river, lake, or aquifer. In the .hydro platform, we tokenize these rights as NFTs with prices ranging from $2,500 for basic research stations to $500,000 for ultra-rare spring source rights.',
      'rwa': 'Real World Assets (RWA) are physical assets tokenized on blockchain. Our platform specializes in water rights tokenization with full regulatory compliance, automated valuation, and ERC-6551 programmable vault accounts.',
      'domain': 'The .hydro domain registry offers water rights domains from $2,500-$500,000. Each domain includes tokenized water rights, AI-powered valuation, and compliance tools for regulatory requirements.',
      'tokenization': 'We convert physical water rights into ERC-721 NFTs with associated ERC-6551 vault accounts. This enables programmable ownership, automated compliance, and seamless trading of water assets.',
    };

    const lowerMessage = message.toLowerCase();
    for (const [key, response] of Object.entries(fallbackResponses)) {
      if (lowerMessage.includes(key)) {
        return NextResponse.json({ message: response });
      }
    }

    return NextResponse.json({ 
      message: "I'm experiencing technical difficulties but I'm here to help with water rights, RWA tokenization, and .hydro domain questions. Please try again or ask a specific question about our platform." 
    });
  }
}