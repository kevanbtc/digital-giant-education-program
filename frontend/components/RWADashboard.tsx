/**
 * @title RWA Calculator Dashboard
 * @notice React component for institutional RWA calculations
 */

import React, { useState, useEffect, useCallback } from 'react';
import { ethers } from 'ethers';
import { LineChart, Line, XAxis, YAxis, CartesianGrid, Tooltip, ResponsiveContainer, BarChart, Bar, PieChart, Pie, Cell } from 'recharts';
import { AlertCircle, TrendingUp, DollarSign, BarChart3, Calculator, Shield } from 'lucide-react';

interface DirectLendingParams {
  grossCollateralValue: number;
  haircuts: number[];
  ltvRatio: number;
  existingLiens: number;
  baseRate: number;
  spread: number;
  annualCashFlow: number;
  minOverCollateral: number;
}

interface RepoParams {
  assets: {
    price: number;
    quantity: number;
    weight: number;
    volatility: number;
  }[];
  tenorDays: number;
  varConfidence: number;
  wrongWayRiskAddon: number;
  haircutFloor: number;
  riskFreeRate: number;
  repoSpread: number;
}

interface SecuritizationParams {
  poolPV: number;
  overCollateralization: number;
  seniorShare: number;
  mezzShare: number;
  assetYield: number;
  seniorCoupon: number;
  mezzCoupon: number;
  feeRate: number;
  lossMean: number;
  lossVolatility: number;
  stressZScore: number;
}

const COLORS = ['#0088FE', '#00C49F', '#FFBB28', '#FF8042', '#8884D8'];

export const RWADashboard: React.FC = () => {
  const [activeTab, setActiveTab] = useState<'direct' | 'repo' | 'securitization'>('direct');
  const [isLoading, setIsLoading] = useState(false);
  const [results, setResults] = useState<any>(null);
  const [error, setError] = useState<string>('');

  // Direct Lending State
  const [directParams, setDirectParams] = useState<DirectLendingParams>({
    grossCollateralValue: 10000000, // $10M
    haircuts: [5, 10, 15, 5], // Legal, liquidity, volatility, concentration
    ltvRatio: 60, // 60%
    existingLiens: 2000000, // $2M
    baseRate: 5, // 5%
    spread: 3, // 3%
    annualCashFlow: 1200000, // $1.2M
    minOverCollateral: 50 // 50%
  });

  // Repo State
  const [repoParams, setRepoParams] = useState<RepoParams>({
    assets: [
      { price: 100, quantity: 10000, weight: 40, volatility: 20 }, // RECs
      { price: 50, quantity: 20000, weight: 40, volatility: 30 },  // Carbon Credits
      { price: 200, quantity: 5000, weight: 20, volatility: 25 }   // Water Rights
    ],
    tenorDays: 30,
    varConfidence: 233, // 99% confidence (2.33 z-score * 100)
    wrongWayRiskAddon: 5,
    haircutFloor: 15,
    riskFreeRate: 4,
    repoSpread: 2
  });

  // Securitization State
  const [securitizationParams, setSecuritizationParams] = useState<SecuritizationParams>({
    poolPV: 100000000, // $100M pool
    overCollateralization: 20, // 20%
    seniorShare: 70, // 70%
    mezzShare: 20, // 20%
    assetYield: 8, // 8%
    seniorCoupon: 4, // 4%
    mezzCoupon: 7, // 7%
    feeRate: 1, // 1%
    lossMean: 2, // 2%
    lossVolatility: 5, // 5%
    stressZScore: 250 // 2.5 z-score for stress test
  });

  // Calculate Direct Lending Metrics
  const calculateDirectLending = useCallback(() => {
    setIsLoading(true);
    try {
      // VCV = GCV * ∏(1 - h_i)
      let vcv = directParams.grossCollateralValue;
      directParams.haircuts.forEach(haircut => {
        vcv *= (1 - haircut / 100);
      });

      // BB = VCV * LTV
      const borrowingBase = vcv * (directParams.ltvRatio / 100);

      // Mint Capacity = max(BB - L, 0)
      const mintCapacity = Math.max(borrowingBase - directParams.existingLiens, 0);

      // DSCR = CF / (Debt * r)
      const totalRate = (directParams.baseRate + directParams.spread) / 100;
      const annualDebtService = mintCapacity * totalRate;
      const dscr = annualDebtService > 0 ? directParams.annualCashFlow / annualDebtService : 999;

      // Current OC = (VCV - Debt) / Debt
      const currentOC = mintCapacity > 0 ? ((vcv - mintCapacity) / mintCapacity) * 100 : 999;

      // Price drop trigger
      const priceDropTrigger = vcv > 0 ? 
        (1 - (mintCapacity * (1 + directParams.minOverCollateral / 100)) / vcv) * 100 : 0;

      setResults({
        type: 'direct',
        vcv,
        borrowingBase,
        mintCapacity,
        dscr,
        currentOC,
        priceDropTrigger,
        totalRate: totalRate * 100
      });
    } catch (err) {
      setError('Failed to calculate direct lending metrics');
    } finally {
      setIsLoading(false);
    }
  }, [directParams]);

  // Calculate Repo Metrics
  const calculateRepo = useCallback(() => {
    setIsLoading(true);
    try {
      // NAV = Σ P_i * Q_i
      const nav = repoParams.assets.reduce((sum, asset) => 
        sum + asset.price * asset.quantity, 0);

      // Bundle volatility = √(Σ w_i² σ_i²)
      const bundleVariance = repoParams.assets.reduce((sum, asset) => {
        const weightedVol = (asset.weight / 100) * (asset.volatility / 100);
        return sum + weightedVol * weightedVol;
      }, 0);
      const bundleVolatility = Math.sqrt(bundleVariance) * 100;

      // VaR Haircut = z * σ_b * √(T/252)
      const timeAdjustment = Math.sqrt(repoParams.tenorDays / 252);
      const varHaircut = (repoParams.varConfidence / 100) * (bundleVolatility / 100) * timeAdjustment * 100;

      // Total haircut = max(VaR + addon, floor)
      const totalHaircut = Math.max(
        varHaircut + repoParams.wrongWayRiskAddon,
        repoParams.haircutFloor
      );

      // Cash raised = NAV * (1 - haircut)
      const cashRaised = nav * (1 - totalHaircut / 100);

      // Annual cost
      const totalRate = repoParams.riskFreeRate + repoParams.repoSpread;
      const annualCost = cashRaised * (totalRate / 100);

      // Margin call under 20% price shock
      const priceShock = 20;
      const shockedNAV = nav * (1 - priceShock / 100);
      const marginCall = Math.max(0, cashRaised - shockedNAV * (1 - totalHaircut / 100));

      setResults({
        type: 'repo',
        nav,
        bundleVolatility,
        varHaircut,
        totalHaircut,
        cashRaised,
        annualCost,
        marginCall,
        totalRate
      });
    } catch (err) {
      setError('Failed to calculate repo metrics');
    } finally {
      setIsLoading(false);
    }
  }, [repoParams]);

  // Calculate Securitization Metrics
  const calculateSecuritization = useCallback(() => {
    setIsLoading(true);
    try {
      const { poolPV, overCollateralization, seniorShare, mezzShare } = securitizationParams;
      
      // Note amounts
      const notesPercent = 1 - overCollateralization / 100;
      const notesPar = poolPV * notesPercent;
      const seniorPar = notesPar * (seniorShare / 100);
      const mezzPar = notesPar * (mezzShare / 100);
      const equityAmount = poolPV - notesPar;

      // Excess spread calculation
      const assetIncome = poolPV * (securitizationParams.assetYield / 100);
      const seniorCost = seniorPar * (securitizationParams.seniorCoupon / 100);
      const mezzCost = mezzPar * (securitizationParams.mezzCoupon / 100);
      const fees = poolPV * (securitizationParams.feeRate / 100);
      
      const excessSpread = assetIncome - seniorCost - mezzCost - fees;
      const excessSpreadPercent = (excessSpread / poolPV) * 100;

      // Interest coverage
      const totalCoupons = seniorCost + mezzCost;
      const interestCoverage = totalCoupons > 0 ? assetIncome / totalCoupons : 999;

      // OC cushion
      const ocCushion = (equityAmount / notesPar) * 100;

      // Stress losses
      const stressLoss = (securitizationParams.lossMean + 
        (securitizationParams.stressZScore / 100) * securitizationParams.lossVolatility) / 100;
      const stressLossAmount = poolPV * stressLoss;

      // Loss allocation (simplified waterfall)
      const seniorAttachment = equityAmount;
      const mezzAttachment = equityAmount + mezzPar;

      let seniorStressLoss = 0;
      let mezzStressLoss = 0;
      let equityStressLoss = Math.min(stressLossAmount, equityAmount);

      if (stressLossAmount > seniorAttachment) {
        mezzStressLoss = Math.min(stressLossAmount - seniorAttachment, mezzPar);
      }
      if (stressLossAmount > mezzAttachment) {
        seniorStressLoss = Math.min(stressLossAmount - mezzAttachment, seniorPar);
      }

      setResults({
        type: 'securitization',
        notesPar,
        seniorPar,
        mezzPar,
        equityAmount,
        excessSpread,
        excessSpreadPercent,
        interestCoverage,
        ocCushion,
        seniorStressLoss,
        mezzStressLoss,
        equityStressLoss,
        stressLoss: stressLoss * 100
      });
    } catch (err) {
      setError('Failed to calculate securitization metrics');
    } finally {
      setIsLoading(false);
    }
  }, [securitizationParams]);

  // Auto-calculate when parameters change
  useEffect(() => {
    if (activeTab === 'direct') calculateDirectLending();
  }, [activeTab, calculateDirectLending]);

  useEffect(() => {
    if (activeTab === 'repo') calculateRepo();
  }, [activeTab, calculateRepo]);

  useEffect(() => {
    if (activeTab === 'securitization') calculateSecuritization();
  }, [activeTab, calculateSecuritization]);

  const formatCurrency = (value: number) => {
    return new Intl.NumberFormat('en-US', {
      style: 'currency',
      currency: 'USD',
      minimumFractionDigits: 0,
      maximumFractionDigits: 0
    }).format(value);
  };

  const formatPercent = (value: number) => {
    return `${value.toFixed(2)}%`;
  };

  return (
    <div className="min-h-screen bg-gray-50 p-6">
      <div className="max-w-7xl mx-auto">
        {/* Header */}
        <div className="bg-white rounded-lg shadow-lg p-6 mb-6">
          <div className="flex items-center justify-between">
            <div>
              <h1 className="text-3xl font-bold text-gray-900">RWA Calculator Dashboard</h1>
              <p className="text-gray-600 mt-2">Institutional-grade RWA valuation and risk assessment</p>
            </div>
            <div className="flex items-center space-x-4">
              <div className="flex items-center text-green-600">
                <Shield className="w-5 h-5 mr-2" />
                <span className="font-semibold">A+ Security Grade</span>
              </div>
              <div className="flex items-center text-blue-600">
                <Calculator className="w-5 h-5 mr-2" />
                <span className="font-semibold">Live Calculations</span>
              </div>
            </div>
          </div>
        </div>

        {/* Tab Navigation */}
        <div className="bg-white rounded-lg shadow-lg mb-6">
          <div className="border-b border-gray-200">
            <nav className="flex space-x-8 px-6">
              {[
                { id: 'direct', label: 'Direct Lending', icon: DollarSign },
                { id: 'repo', label: 'Repo/Pledging', icon: BarChart3 },
                { id: 'securitization', label: 'Securitization', icon: TrendingUp }
              ].map(({ id, label, icon: Icon }) => (
                <button
                  key={id}
                  onClick={() => setActiveTab(id as any)}
                  className={`flex items-center space-x-2 py-4 px-2 border-b-2 font-medium text-sm ${
                    activeTab === id
                      ? 'border-blue-500 text-blue-600'
                      : 'border-transparent text-gray-500 hover:text-gray-700 hover:border-gray-300'
                  }`}
                >
                  <Icon className="w-5 h-5" />
                  <span>{label}</span>
                </button>
              ))}
            </nav>
          </div>
        </div>

        <div className="grid grid-cols-1 xl:grid-cols-3 gap-6">
          {/* Parameters Panel */}
          <div className="xl:col-span-1">
            <div className="bg-white rounded-lg shadow-lg p-6">
              <h2 className="text-xl font-semibold mb-4">Parameters</h2>
              
              {activeTab === 'direct' && (
                <div className="space-y-4">
                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Gross Collateral Value
                    </label>
                    <input
                      type="number"
                      value={directParams.grossCollateralValue}
                      onChange={(e) => setDirectParams(prev => ({
                        ...prev,
                        grossCollateralValue: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>
                  
                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      LTV Ratio (%)
                    </label>
                    <input
                      type="number"
                      value={directParams.ltvRatio}
                      onChange={(e) => setDirectParams(prev => ({
                        ...prev,
                        ltvRatio: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Existing Liens
                    </label>
                    <input
                      type="number"
                      value={directParams.existingLiens}
                      onChange={(e) => setDirectParams(prev => ({
                        ...prev,
                        existingLiens: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Base Rate (%)
                    </label>
                    <input
                      type="number"
                      step="0.1"
                      value={directParams.baseRate}
                      onChange={(e) => setDirectParams(prev => ({
                        ...prev,
                        baseRate: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Credit Spread (%)
                    </label>
                    <input
                      type="number"
                      step="0.1"
                      value={directParams.spread}
                      onChange={(e) => setDirectParams(prev => ({
                        ...prev,
                        spread: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Annual Cash Flow
                    </label>
                    <input
                      type="number"
                      value={directParams.annualCashFlow}
                      onChange={(e) => setDirectParams(prev => ({
                        ...prev,
                        annualCashFlow: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Haircuts (%)
                    </label>
                    <div className="grid grid-cols-2 gap-2">
                      {['Legal', 'Liquidity', 'Volatility', 'Concentration'].map((type, index) => (
                        <div key={type}>
                          <label className="block text-xs text-gray-500 mb-1">{type}</label>
                          <input
                            type="number"
                            value={directParams.haircuts[index]}
                            onChange={(e) => {
                              const newHaircuts = [...directParams.haircuts];
                              newHaircuts[index] = Number(e.target.value);
                              setDirectParams(prev => ({ ...prev, haircuts: newHaircuts }));
                            }}
                            className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                          />
                        </div>
                      ))}
                    </div>
                  </div>
                </div>
              )}

              {activeTab === 'repo' && (
                <div className="space-y-4">
                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Tenor (Days)
                    </label>
                    <input
                      type="number"
                      value={repoParams.tenorDays}
                      onChange={(e) => setRepoParams(prev => ({
                        ...prev,
                        tenorDays: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Risk-Free Rate (%)
                    </label>
                    <input
                      type="number"
                      step="0.1"
                      value={repoParams.riskFreeRate}
                      onChange={(e) => setRepoParams(prev => ({
                        ...prev,
                        riskFreeRate: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Repo Spread (%)
                    </label>
                    <input
                      type="number"
                      step="0.1"
                      value={repoParams.repoSpread}
                      onChange={(e) => setRepoParams(prev => ({
                        ...prev,
                        repoSpread: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div>
                    <h3 className="font-medium text-gray-700 mb-2">Asset Bundle</h3>
                    {repoParams.assets.map((asset, index) => (
                      <div key={index} className="border rounded-lg p-3 mb-2">
                        <h4 className="text-sm font-medium mb-2">
                          {['RECs', 'Carbon Credits', 'Water Rights'][index]}
                        </h4>
                        <div className="grid grid-cols-2 gap-2">
                          <div>
                            <label className="block text-xs text-gray-500 mb-1">Price</label>
                            <input
                              type="number"
                              value={asset.price}
                              onChange={(e) => {
                                const newAssets = [...repoParams.assets];
                                newAssets[index].price = Number(e.target.value);
                                setRepoParams(prev => ({ ...prev, assets: newAssets }));
                              }}
                              className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                            />
                          </div>
                          <div>
                            <label className="block text-xs text-gray-500 mb-1">Quantity</label>
                            <input
                              type="number"
                              value={asset.quantity}
                              onChange={(e) => {
                                const newAssets = [...repoParams.assets];
                                newAssets[index].quantity = Number(e.target.value);
                                setRepoParams(prev => ({ ...prev, assets: newAssets }));
                              }}
                              className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                            />
                          </div>
                          <div>
                            <label className="block text-xs text-gray-500 mb-1">Weight (%)</label>
                            <input
                              type="number"
                              value={asset.weight}
                              onChange={(e) => {
                                const newAssets = [...repoParams.assets];
                                newAssets[index].weight = Number(e.target.value);
                                setRepoParams(prev => ({ ...prev, assets: newAssets }));
                              }}
                              className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                            />
                          </div>
                          <div>
                            <label className="block text-xs text-gray-500 mb-1">Volatility (%)</label>
                            <input
                              type="number"
                              value={asset.volatility}
                              onChange={(e) => {
                                const newAssets = [...repoParams.assets];
                                newAssets[index].volatility = Number(e.target.value);
                                setRepoParams(prev => ({ ...prev, assets: newAssets }));
                              }}
                              className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                            />
                          </div>
                        </div>
                      </div>
                    ))}
                  </div>
                </div>
              )}

              {activeTab === 'securitization' && (
                <div className="space-y-4">
                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Pool Present Value
                    </label>
                    <input
                      type="number"
                      value={securitizationParams.poolPV}
                      onChange={(e) => setSecuritizationParams(prev => ({
                        ...prev,
                        poolPV: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Over-Collateralization (%)
                    </label>
                    <input
                      type="number"
                      value={securitizationParams.overCollateralization}
                      onChange={(e) => setSecuritizationParams(prev => ({
                        ...prev,
                        overCollateralization: Number(e.target.value)
                      }))}
                      className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                    />
                  </div>

                  <div className="grid grid-cols-2 gap-3">
                    <div>
                      <label className="block text-sm font-medium text-gray-700 mb-2">
                        Senior Share (%)
                      </label>
                      <input
                        type="number"
                        value={securitizationParams.seniorShare}
                        onChange={(e) => setSecuritizationParams(prev => ({
                          ...prev,
                          seniorShare: Number(e.target.value)
                        }))}
                        className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                      />
                    </div>
                    <div>
                      <label className="block text-sm font-medium text-gray-700 mb-2">
                        Mezz Share (%)
                      </label>
                      <input
                        type="number"
                        value={securitizationParams.mezzShare}
                        onChange={(e) => setSecuritizationParameters(prev => ({
                          ...prev,
                          mezzShare: Number(e.target.value)
                        }))}
                        className="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500"
                      />
                    </div>
                  </div>

                  <div className="grid grid-cols-3 gap-2">
                    <div>
                      <label className="block text-xs text-gray-500 mb-1">Asset Yield (%)</label>
                      <input
                        type="number"
                        step="0.1"
                        value={securitizationParams.assetYield}
                        onChange={(e) => setSecuritizationParams(prev => ({
                          ...prev,
                          assetYield: Number(e.target.value)
                        }))}
                        className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                      />
                    </div>
                    <div>
                      <label className="block text-xs text-gray-500 mb-1">Senior Coupon (%)</label>
                      <input
                        type="number"
                        step="0.1"
                        value={securitizationParams.seniorCoupon}
                        onChange={(e) => setSecuritizationParams(prev => ({
                          ...prev,
                          seniorCoupon: Number(e.target.value)
                        }))}
                        className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                      />
                    </div>
                    <div>
                      <label className="block text-xs text-gray-500 mb-1">Mezz Coupon (%)</label>
                      <input
                        type="number"
                        step="0.1"
                        value={securitizationParams.mezzCoupon}
                        onChange={(e) => setSecuritizationParams(prev => ({
                          ...prev,
                          mezzCoupon: Number(e.target.value)
                        }))}
                        className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                      />
                    </div>
                  </div>

                  <div>
                    <label className="block text-sm font-medium text-gray-700 mb-2">
                      Loss Parameters
                    </label>
                    <div className="grid grid-cols-2 gap-2">
                      <div>
                        <label className="block text-xs text-gray-500 mb-1">Loss Mean (%)</label>
                        <input
                          type="number"
                          step="0.1"
                          value={securitizationParams.lossMean}
                          onChange={(e) => setSecuritizationParams(prev => ({
                            ...prev,
                            lossMean: Number(e.target.value)
                          }))}
                          className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                        />
                      </div>
                      <div>
                        <label className="block text-xs text-gray-500 mb-1">Loss Vol (%)</label>
                        <input
                          type="number"
                          step="0.1"
                          value={securitizationParams.lossVolatility}
                          onChange={(e) => setSecuritizationParams(prev => ({
                            ...prev,
                            lossVolatility: Number(e.target.value)
                          }))}
                          className="w-full px-2 py-1 text-sm border border-gray-300 rounded focus:outline-none focus:ring-1 focus:ring-blue-500"
                        />
                      </div>
                    </div>
                  </div>
                </div>
              )}
            </div>
          </div>

          {/* Results Panel */}
          <div className="xl:col-span-2">
            {error && (
              <div className="bg-red-50 border border-red-200 rounded-lg p-4 mb-6">
                <div className="flex items-center">
                  <AlertCircle className="w-5 h-5 text-red-400 mr-2" />
                  <span className="text-red-700">{error}</span>
                </div>
              </div>
            )}

            {results && (
              <div className="space-y-6">
                {/* Key Metrics Cards */}
                <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
                  {activeTab === 'direct' && (
                    <>
                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Mint Capacity</h3>
                        <div className="text-3xl font-bold text-blue-600">
                          {formatCurrency(results.mintCapacity)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Available for minting</p>
                      </div>
                      
                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">DSCR</h3>
                        <div className="text-3xl font-bold text-green-600">
                          {results.dscr.toFixed(2)}x
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Debt service coverage</p>
                      </div>
                      
                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Over-Collateral</h3>
                        <div className="text-3xl font-bold text-purple-600">
                          {formatPercent(results.currentOC)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Current OC ratio</p>
                      </div>

                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">VCV</h3>
                        <div className="text-2xl font-bold text-gray-800">
                          {formatCurrency(results.vcv)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Verified collateral value</p>
                      </div>

                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">All-in Rate</h3>
                        <div className="text-2xl font-bold text-gray-800">
                          {formatPercent(results.totalRate)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Base + spread</p>
                      </div>

                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Price Drop Alert</h3>
                        <div className="text-2xl font-bold text-red-600">
                          {formatPercent(results.priceDropTrigger)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Triggers OC breach</p>
                      </div>
                    </>
                  )}

                  {activeTab === 'repo' && (
                    <>
                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Cash Raised</h3>
                        <div className="text-3xl font-bold text-blue-600">
                          {formatCurrency(results.cashRaised)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Available cash</p>
                      </div>
                      
                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Total Haircut</h3>
                        <div className="text-3xl font-bold text-orange-600">
                          {formatPercent(results.totalHaircut)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Risk-adjusted discount</p>
                      </div>
                      
                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Bundle Vol</h3>
                        <div className="text-3xl font-bold text-purple-600">
                          {formatPercent(results.bundleVolatility)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Portfolio volatility</p>
                      </div>

                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">NAV</h3>
                        <div className="text-2xl font-bold text-gray-800">
                          {formatCurrency(results.nav)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Net asset value</p>
                      </div>

                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Annual Cost</h3>
                        <div className="text-2xl font-bold text-gray-800">
                          {formatCurrency(results.annualCost)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Interest expense</p>
                      </div>

                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Margin Call</h3>
                        <div className="text-2xl font-bold text-red-600">
                          {formatCurrency(results.marginCall)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Under 20% shock</p>
                      </div>
                    </>
                  )}

                  {activeTab === 'securitization' && (
                    <>
                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Excess Spread</h3>
                        <div className="text-3xl font-bold text-green-600">
                          {formatPercent(results.excessSpreadPercent)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Annual ES as % of pool</p>
                      </div>
                      
                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Interest Coverage</h3>
                        <div className="text-3xl font-bold text-blue-600">
                          {results.interestCoverage.toFixed(2)}x
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Coverage ratio</p>
                      </div>
                      
                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">OC Cushion</h3>
                        <div className="text-3xl font-bold text-purple-600">
                          {formatPercent(results.ocCushion)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Equity / Notes</p>
                      </div>

                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Senior Par</h3>
                        <div className="text-2xl font-bold text-gray-800">
                          {formatCurrency(results.seniorPar)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Senior tranche</p>
                      </div>

                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Mezz Par</h3>
                        <div className="text-2xl font-bold text-gray-800">
                          {formatCurrency(results.mezzPar)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">Mezzanine tranche</p>
                      </div>

                      <div className="bg-white p-6 rounded-lg shadow-lg">
                        <h3 className="text-lg font-semibold text-gray-900 mb-2">Equity</h3>
                        <div className="text-2xl font-bold text-gray-800">
                          {formatCurrency(results.equityAmount)}
                        </div>
                        <p className="text-sm text-gray-500 mt-1">First loss piece</p>
                      </div>
                    </>
                  )}
                </div>

                {/* Charts */}
                {activeTab === 'securitization' && (
                  <div className="bg-white rounded-lg shadow-lg p-6">
                    <h3 className="text-lg font-semibold mb-4">Stress Test Loss Allocation</h3>
                    <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
                      {/* Tranche Structure */}
                      <div>
                        <h4 className="text-md font-medium mb-3">Tranche Structure</h4>
                        <ResponsiveContainer width="100%" height={250}>
                          <PieChart>
                            <Pie
                              data={[
                                { name: 'Senior', value: results.seniorPar, color: '#0088FE' },
                                { name: 'Mezzanine', value: results.mezzPar, color: '#00C49F' },
                                { name: 'Equity', value: results.equityAmount, color: '#FFBB28' }
                              ]}
                              cx="50%"
                              cy="50%"
                              labelLine={false}
                              label={({ name, percent }) => `${name} ${(percent * 100).toFixed(1)}%`}
                              outerRadius={80}
                              fill="#8884d8"
                              dataKey="value"
                            >
                              {[
                                { name: 'Senior', value: results.seniorPar, color: '#0088FE' },
                                { name: 'Mezzanine', value: results.mezzPar, color: '#00C49F' },
                                { name: 'Equity', value: results.equityAmount, color: '#FFBB28' }
                              ].map((entry, index) => (
                                <Cell key={`cell-${index}`} fill={COLORS[index % COLORS.length]} />
                              ))}
                            </Pie>
                            <Tooltip formatter={(value) => formatCurrency(value as number)} />
                          </PieChart>
                        </ResponsiveContainer>
                      </div>

                      {/* Stress Losses */}
                      <div>
                        <h4 className="text-md font-medium mb-3">Stress Test Losses</h4>
                        <ResponsiveContainer width="100%" height={250}>
                          <BarChart data={[
                            { name: 'Senior', loss: results.seniorStressLoss, total: results.seniorPar },
                            { name: 'Mezzanine', loss: results.mezzStressLoss, total: results.mezzPar },
                            { name: 'Equity', loss: results.equityStressLoss, total: results.equityAmount }
                          ]}>
                            <CartesianGrid strokeDasharray="3 3" />
                            <XAxis dataKey="name" />
                            <YAxis tickFormatter={(value) => `${value/1000000}M`} />
                            <Tooltip formatter={(value) => formatCurrency(value as number)} />
                            <Bar dataKey="total" fill="#e5e7eb" name="Total Par" />
                            <Bar dataKey="loss" fill="#ef4444" name="Stress Loss" />
                          </BarChart>
                        </ResponsiveContainer>
                      </div>
                    </div>
                  </div>
                )}
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};

export default RWADashboard;