/** @type {import('next').NextConfig} */
const nextConfig = {
  webpack: (config) => {
    config.resolve.fallback = {
      fs: false,
      net: false,
      tls: false,
    };
    return config;
  },
  images: {
    domains: ['ipfs.io', 'gateway.pinata.cloud'],
  },
  env: {
    NEXT_PUBLIC_HYDRO_REGISTRY: '0x0000000000000000000000000000000000000000', // Will be updated after deployment
    OPENAI_API_KEY: process.env.OPENAI_API_KEY,
    PINATA_JWT: process.env.PINATA_JWT,
  },
};

export default nextConfig;