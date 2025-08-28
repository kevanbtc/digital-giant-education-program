'use client';

import { Canvas, useFrame } from '@react-three/fiber';
import { OrbitControls, Environment, Float, Text3D, Center } from '@react-three/drei';
import { useRef, useState } from 'react';
import * as THREE from 'three';

function WaterSphere({ position, scale = 1, color = '#0ea5e9' }: { 
  position: [number, number, number]; 
  scale?: number;
  color?: string;
}) {
  const meshRef = useRef<THREE.Mesh>(null);
  const [hovered, setHovered] = useState(false);

  useFrame((state) => {
    if (meshRef.current) {
      meshRef.current.rotation.x = Math.sin(state.clock.elapsedTime) * 0.1;
      meshRef.current.rotation.y = state.clock.elapsedTime * 0.2;
      meshRef.current.position.y = position[1] + Math.sin(state.clock.elapsedTime * 2) * 0.1;
    }
  });

  return (
    <Float speed={2} rotationIntensity={0.5} floatIntensity={0.5}>
      <mesh
        ref={meshRef}
        position={position}
        scale={hovered ? scale * 1.2 : scale}
        onPointerOver={() => setHovered(true)}
        onPointerOut={() => setHovered(false)}
      >
        <sphereGeometry args={[1, 32, 32]} />
        <meshPhysicalMaterial
          color={color}
          transparent
          opacity={0.7}
          roughness={0}
          metalness={0.1}
          clearcoat={1}
          clearcoatRoughness={0}
          transmission={0.9}
          thickness={0.5}
        />
      </mesh>
    </Float>
  );
}

function WaterDroplets() {
  const positions = Array.from({ length: 20 }, () => [
    (Math.random() - 0.5) * 20,
    (Math.random() - 0.5) * 10,
    (Math.random() - 0.5) * 20,
  ]) as [number, number, number][];

  return (
    <>
      {positions.map((position, index) => (
        <WaterSphere
          key={index}
          position={position}
          scale={Math.random() * 0.3 + 0.1}
          color={`hsl(${180 + Math.random() * 40}, 70%, ${50 + Math.random() * 30}%)`}
        />
      ))}
    </>
  );
}

function HydroText() {
  return (
    <Center position={[0, 2, 0]}>
      <Text3D
        font="/fonts/Inter_Bold.json"
        size={1.5}
        height={0.2}
        curveSegments={12}
        bevelEnabled
        bevelThickness={0.02}
        bevelSize={0.02}
        bevelOffset={0}
        bevelSegments={5}
      >
        .hydro
        <meshPhysicalMaterial
          color="#22d3ee"
          transparent
          opacity={0.9}
          roughness={0.1}
          metalness={0.8}
          clearcoat={1}
          clearcoatRoughness={0}
        />
      </Text3D>
    </Center>
  );
}

export default function WaterScene() {
  return (
    <div className="w-full h-96 rounded-2xl overflow-hidden glass-panel">
      <Canvas
        camera={{ position: [0, 0, 8], fov: 75 }}
        style={{ background: 'transparent' }}
      >
        <Environment preset="city" />
        <ambientLight intensity={0.5} />
        <pointLight position={[10, 10, 10]} intensity={1} color="#0ea5e9" />
        <pointLight position={[-10, -10, -10]} intensity={0.5} color="#22d3ee" />
        
        <HydroText />
        <WaterSphere position={[0, -1, 0]} scale={2} color="#0284c7" />
        <WaterDroplets />
        
        <OrbitControls
          enableZoom={false}
          enablePan={false}
          autoRotate
          autoRotateSpeed={1}
          maxPolarAngle={Math.PI / 1.8}
          minPolarAngle={Math.PI / 3}
        />
      </Canvas>
    </div>
  );
}