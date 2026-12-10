import { expect, test } from 'e2e';
import {
  createRepository,
  fileName,
  folderName,
  openRepository,
  resetApp,
  seedFile,
} from './support.ts';

test.describe('status', () => {
  test.beforeEach(async ({ app, device }) => {
    await resetApp(app, device);
  });

  test('作業ツリーに足したファイルが未追跡で出る', async ({ device, screen }) => {
    await createRepository(screen, folderName);
    seedFile(device.unstable_raw.deviceId, folderName, 'alpha\n');

    await openRepository(screen, folderName);

    await expect(screen.getByTestId(`repo.status.path.${fileName}`)).toHaveText(fileName);
    await expect(screen.getByTestId(`repo.status.caption.${fileName}`)).toHaveText('未追跡');
  });
});
