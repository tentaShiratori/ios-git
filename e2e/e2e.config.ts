import type { E2EConfig } from 'e2e';
import { mobile } from '@e2e-dev/mobile';

export default {
  tests: '*.e2e.ts',
  targets: [
    {
      name: 'ios',
      engine: mobile({ platform: 'ios', device: 'iPad Pro 13-inch (M5)' }),
      app: { bundleId: 'jp.tentashiratori.ios-git' },
    },
  ],
  workers: 1,
} satisfies E2EConfig;
