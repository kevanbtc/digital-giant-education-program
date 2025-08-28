'use client';

import { useState } from 'react';
import { motion } from 'framer-motion';
import { 
  BookOpenIcon, 
  AcademicCapIcon, 
  CheckCircleIcon,
  PlayIcon,
  DocumentTextIcon,
  BeakerIcon,
  CogIcon,
  TrophyIcon 
} from '@heroicons/react/24/outline';

interface Track {
  id: string;
  title: string;
  description: string;
  icon: any;
  difficulty: 'Beginner' | 'Intermediate' | 'Advanced';
  duration: string;
  lessons: number;
  completed: number;
  labs: string[];
  color: string;
}

interface Lab {
  id: string;
  title: string;
  description: string;
  type: 'simulation' | 'contract' | 'analysis' | 'practical';
  estimatedTime: string;
  prerequisites: string[];
  completed: boolean;
}

const tracks: Track[] = [
  {
    id: 'water-rights-101',
    title: 'Water Rights 101',
    description: 'Comprehensive introduction to water rights law, types, and jurisdictions across all 50 states.',
    icon: BookOpenIcon,
    difficulty: 'Beginner',
    duration: '4 hours',
    lessons: 8,
    completed: 0,
    labs: ['domain-registration', 'rights-comparison', 'jurisdiction-mapping'],
    color: 'hydro-blue'
  },
  {
    id: 'compliance-deep-dive',
    title: 'Compliance & Regulatory Framework',
    description: 'Deep dive into FATF, Basel III/IV, ISO 20022, MiCA, and water-specific regulations.',
    icon: DocumentTextIcon,
    difficulty: 'Intermediate',
    duration: '6 hours',
    lessons: 12,
    completed: 0,
    labs: ['kyc-simulation', 'policy-pack-creation', 'sanctions-screening'],
    color: 'water-cyan'
  },
  {
    id: 'tokenization-lab',
    title: 'RWA Tokenization Workshop',
    description: 'Hands-on experience with real-world asset tokenization using water rights.',
    icon: BeakerIcon,
    difficulty: 'Intermediate',
    duration: '8 hours',
    lessons: 16,
    completed: 0,
    labs: ['tba-vault-creation', 'valuation-feeds', 'chainlink-integration'],
    color: 'purple'
  },
  {
    id: 'operations',
    title: 'Platform Operations',
    description: 'Master domain renewals, dispute resolution, affiliate operations, and system monitoring.',
    icon: CogIcon,
    difficulty: 'Advanced',
    duration: '5 hours',
    lessons: 10,
    completed: 0,
    labs: ['renewal-automation', 'dispute-arbitration', 'oracle-maintenance'],
    color: 'green'
  }
];

const labs: Lab[] = [
  {
    id: 'domain-registration',
    title: 'Register Your First Water Rights Domain',
    description: 'Complete walkthrough of registering a water rights domain with TBA vault creation.',
    type: 'practical',
    estimatedTime: '30 min',
    prerequisites: [],
    completed: false
  },
  {
    id: 'kyc-simulation',
    title: 'KYC Compliance Simulation',
    description: 'Simulate the KYC process for different user types and compliance levels.',
    type: 'simulation',
    estimatedTime: '45 min',
    prerequisites: ['water-rights-101'],
    completed: false
  },
  {
    id: 'valuation-feeds',
    title: 'Real-time Valuation Integration',
    description: 'Connect to Chainlink oracles and implement real-time water rights valuations.',
    type: 'contract',
    estimatedTime: '60 min',
    prerequisites: ['compliance-deep-dive'],
    completed: false
  },
  {
    id: 'premium-transfer',
    title: 'Premium Domain Transfer with Compliance',
    description: 'Execute a premium water rights transfer with full KYC gates and pacs.008 proof.',
    type: 'practical',
    estimatedTime: '90 min',
    prerequisites: ['tokenization-lab', 'compliance-deep-dive'],
    completed: false
  }
];

export default function LearnPage() {
  const [selectedTrack, setSelectedTrack] = useState<string | null>(null);
  const [activeTab, setActiveTab] = useState<'tracks' | 'labs' | 'progress'>('tracks');

  return (
    <div className="min-h-screen pt-24 pb-20">
      <div className="container mx-auto px-6">
        {/* Header */}
        <div className="text-center mb-12">
          <motion.h1
            initial={{ opacity: 0, y: 30 }}
            animate={{ opacity: 1, y: 0 }}
            className="text-5xl font-bold text-water-shimmer mb-4"
          >
            Water Rights Education Hub
          </motion.h1>
          <p className="text-xl text-white/80 mb-8 max-w-3xl mx-auto">
            Master water rights law, RWA tokenization, and blockchain compliance through interactive courses and hands-on labs powered by your AI assistant.
          </p>
        </div>

        {/* Navigation Tabs */}
        <div className="glass-panel p-2 mb-8 max-w-md mx-auto">
          <div className="flex space-x-2">
            {[
              { id: 'tracks', label: 'Learning Tracks', icon: AcademicCapIcon },
              { id: 'labs', label: 'Hands-on Labs', icon: BeakerIcon },
              { id: 'progress', label: 'My Progress', icon: TrophyIcon }
            ].map((tab) => (
              <button
                key={tab.id}
                onClick={() => setActiveTab(tab.id as any)}
                className={`flex-1 flex items-center justify-center space-x-2 px-4 py-3 rounded-lg transition-all ${
                  activeTab === tab.id
                    ? 'bg-white/20 text-white'
                    : 'text-white/70 hover:text-white hover:bg-white/10'
                }`}
              >
                <tab.icon className="w-4 h-4" />
                <span className="text-sm font-medium">{tab.label}</span>
              </button>
            ))}
          </div>
        </div>

        {/* Learning Tracks Tab */}
        {activeTab === 'tracks' && (
          <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            className="grid md:grid-cols-2 gap-8"
          >
            {tracks.map((track, index) => (
              <motion.div
                key={track.id}
                initial={{ opacity: 0, y: 50 }}
                animate={{ opacity: 1, y: 0 }}
                transition={{ delay: index * 0.1 }}
                className="domain-card group cursor-pointer"
                onClick={() => setSelectedTrack(selectedTrack === track.id ? null : track.id)}
              >
                <div className="flex items-start space-x-4 mb-4">
                  <div className={`p-3 rounded-xl bg-${track.color}-500/20 group-hover:scale-110 transition-transform`}>
                    <track.icon className={`w-6 h-6 text-${track.color}-400`} />
                  </div>
                  <div className="flex-1">
                    <h3 className="text-xl font-semibold text-white mb-2">{track.title}</h3>
                    <div className="flex items-center space-x-4 text-sm text-white/60 mb-3">
                      <span className={`px-2 py-1 rounded text-xs ${
                        track.difficulty === 'Beginner' ? 'bg-green-500/20 text-green-300' :
                        track.difficulty === 'Intermediate' ? 'bg-yellow-500/20 text-yellow-300' :
                        'bg-red-500/20 text-red-300'
                      }`}>
                        {track.difficulty}
                      </span>
                      <span>{track.duration}</span>
                      <span>{track.lessons} lessons</span>
                    </div>
                  </div>
                </div>
                
                <p className="text-white/80 mb-4">{track.description}</p>
                
                {/* Progress Bar */}
                <div className="mb-4">
                  <div className="flex justify-between text-sm text-white/60 mb-1">
                    <span>Progress</span>
                    <span>{Math.round((track.completed / track.lessons) * 100)}%</span>
                  </div>
                  <div className="w-full bg-white/10 rounded-full h-2">
                    <div 
                      className={`bg-${track.color}-400 h-2 rounded-full transition-all`}
                      style={{ width: `${(track.completed / track.lessons) * 100}%` }}
                    />
                  </div>
                </div>

                {/* Expandable Labs Section */}
                {selectedTrack === track.id && (
                  <motion.div
                    initial={{ height: 0, opacity: 0 }}
                    animate={{ height: 'auto', opacity: 1 }}
                    className="border-t border-white/10 pt-4 mt-4"
                  >
                    <h4 className="text-white font-semibold mb-3">Included Labs:</h4>
                    <div className="space-y-2">
                      {track.labs.map((labId) => {
                        const lab = labs.find(l => l.id === labId);
                        return lab ? (
                          <div key={labId} className="flex items-center space-x-3 p-3 bg-white/5 rounded-lg">
                            <BeakerIcon className="w-4 h-4 text-water-cyan-400" />
                            <div className="flex-1">
                              <p className="text-white text-sm font-medium">{lab.title}</p>
                              <p className="text-white/60 text-xs">{lab.estimatedTime}</p>
                            </div>
                            {lab.completed && <CheckCircleIcon className="w-4 h-4 text-green-400" />}
                          </div>
                        ) : null;
                      })}
                    </div>
                    <button className="w-full glass-button text-white py-3 mt-4 ai-glow">
                      <PlayIcon className="w-4 h-4 inline mr-2" />
                      Start Track
                    </button>
                  </motion.div>
                )}
              </motion.div>
            ))}
          </motion.div>
        )}

        {/* Labs Tab */}
        {activeTab === 'labs' && (
          <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            className="grid md:grid-cols-2 lg:grid-cols-3 gap-6"
          >
            {labs.map((lab, index) => (
              <motion.div
                key={lab.id}
                initial={{ opacity: 0, y: 50 }}
                animate={{ opacity: 1, y: 0 }}
                transition={{ delay: index * 0.1 }}
                className="domain-card group"
              >
                <div className="flex items-center justify-between mb-4">
                  <div className={`p-2 rounded-lg ${
                    lab.type === 'simulation' ? 'bg-blue-500/20 text-blue-400' :
                    lab.type === 'contract' ? 'bg-purple-500/20 text-purple-400' :
                    lab.type === 'analysis' ? 'bg-yellow-500/20 text-yellow-400' :
                    'bg-green-500/20 text-green-400'
                  }`}>
                    <BeakerIcon className="w-4 h-4" />
                  </div>
                  {lab.completed && <CheckCircleIcon className="w-5 h-5 text-green-400" />}
                </div>
                
                <h3 className="text-lg font-semibold text-white mb-2">{lab.title}</h3>
                <p className="text-white/70 text-sm mb-4">{lab.description}</p>
                
                <div className="flex items-center justify-between text-xs text-white/60 mb-4">
                  <span className="capitalize">{lab.type}</span>
                  <span>{lab.estimatedTime}</span>
                </div>
                
                {lab.prerequisites.length > 0 && (
                  <div className="mb-4">
                    <p className="text-xs text-white/60 mb-2">Prerequisites:</p>
                    <div className="flex flex-wrap gap-1">
                      {lab.prerequisites.map((prereq) => (
                        <span key={prereq} className="text-xs bg-white/10 text-white/70 px-2 py-1 rounded">
                          {prereq.replace('-', ' ')}
                        </span>
                      ))}
                    </div>
                  </div>
                )}
                
                <button 
                  className={`w-full glass-button text-white py-2 text-sm ${
                    lab.completed ? 'bg-green-500/20' : 'hover:bg-white/20'
                  } transition-all`}
                >
                  {lab.completed ? 'Review Lab' : 'Start Lab'}
                </button>
              </motion.div>
            ))}
          </motion.div>
        )}

        {/* Progress Tab */}
        {activeTab === 'progress' && (
          <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            className="max-w-4xl mx-auto"
          >
            <div className="glass-panel p-8 mb-8">
              <h2 className="text-2xl font-bold text-white mb-6">Your Learning Journey</h2>
              
              {/* Overall Progress */}
              <div className="grid md:grid-cols-3 gap-6 mb-8">
                <div className="text-center">
                  <div className="text-3xl font-bold text-water-cyan-400 mb-2">0%</div>
                  <p className="text-white/70">Overall Progress</p>
                </div>
                <div className="text-center">
                  <div className="text-3xl font-bold text-hydro-blue-400 mb-2">0</div>
                  <p className="text-white/70">Labs Completed</p>
                </div>
                <div className="text-center">
                  <div className="text-3xl font-bold text-green-400 mb-2">0h</div>
                  <p className="text-white/70">Study Time</p>
                </div>
              </div>
              
              {/* Track Progress */}
              <div className="space-y-6">
                {tracks.map((track) => (
                  <div key={track.id} className="border border-white/10 rounded-xl p-6">
                    <div className="flex items-center space-x-3 mb-4">
                      <track.icon className={`w-6 h-6 text-${track.color}-400`} />
                      <h3 className="text-lg font-semibold text-white">{track.title}</h3>
                    </div>
                    
                    <div className="grid md:grid-cols-3 gap-4">
                      <div>
                        <p className="text-white/60 text-sm mb-1">Lessons</p>
                        <div className="flex items-center space-x-2">
                          <div className="flex-1 bg-white/10 rounded-full h-2">
                            <div 
                              className={`bg-${track.color}-400 h-2 rounded-full`}
                              style={{ width: `${(track.completed / track.lessons) * 100}%` }}
                            />
                          </div>
                          <span className="text-white text-sm">{track.completed}/{track.lessons}</span>
                        </div>
                      </div>
                      
                      <div>
                        <p className="text-white/60 text-sm mb-1">Labs</p>
                        <p className="text-white">{track.labs.length} available</p>
                      </div>
                      
                      <div>
                        <p className="text-white/60 text-sm mb-1">Next</p>
                        <p className="text-white text-sm">
                          {track.completed === 0 ? 'Get started' : 
                           track.completed === track.lessons ? 'Complete!' : 
                           `Lesson ${track.completed + 1}`}
                        </p>
                      </div>
                    </div>
                  </div>
                ))}
              </div>
            </div>

            {/* Achievements */}
            <div className="glass-panel p-8">
              <h3 className="text-xl font-bold text-white mb-6">Achievements</h3>
              <div className="grid md:grid-cols-2 lg:grid-cols-4 gap-6">
                {[
                  { title: 'First Steps', description: 'Completed first lesson', earned: false },
                  { title: 'Lab Master', description: 'Completed 5 labs', earned: false },
                  { title: 'Compliance Expert', description: 'Mastered regulatory framework', earned: false },
                  { title: 'RWA Pioneer', description: 'Successfully tokenized water rights', earned: false }
                ].map((achievement, index) => (
                  <div key={index} className={`p-4 rounded-xl border-2 transition-all ${
                    achievement.earned 
                      ? 'border-yellow-400 bg-yellow-400/10' 
                      : 'border-white/20 bg-white/5'
                  }`}>
                    <TrophyIcon className={`w-8 h-8 mb-3 ${
                      achievement.earned ? 'text-yellow-400' : 'text-white/40'
                    }`} />
                    <h4 className="text-white font-semibold mb-1">{achievement.title}</h4>
                    <p className="text-white/60 text-sm">{achievement.description}</p>
                  </div>
                ))}
              </div>
            </div>
          </motion.div>
        )}

        {/* Quick Start CTA */}
        <div className="text-center mt-16">
          <div className="glass-panel p-8 max-w-2xl mx-auto">
            <h3 className="text-2xl font-bold text-white mb-4">Ready to Start Learning?</h3>
            <p className="text-white/80 mb-6">
              Begin with Water Rights 101 or jump into a hands-on lab. Your AI assistant is ready to help guide you through every step.
            </p>
            <div className="flex flex-col sm:flex-row gap-4 justify-center">
              <button className="glass-button text-white font-semibold px-6 py-3 ai-glow">
                <BookOpenIcon className="w-5 h-5 inline mr-2" />
                Start Learning Track
              </button>
              <button className="glass-button text-white font-semibold px-6 py-3">
                <BeakerIcon className="w-5 h-5 inline mr-2" />
                Try a Lab
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}