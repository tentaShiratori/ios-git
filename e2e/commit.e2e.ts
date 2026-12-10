import { expect, test } from 'e2e';
import {
  createRepository,
  fileName,
  folderName,
  openRepository,
  resetApp,
  saveIdentity,
  seedFile,
} from './support.ts';

test.describe('commit', () => {
  test.beforeEach(async ({ app, device }) => {
    await resetApp(app, device);
  });

  test('著者とメッセージでコミットすると変更が無くなる', async ({ device, screen }) => {
    await createRepository(screen, folderName);
    seedFile(device.unstable_raw.deviceId, folderName, 'alpha\n');
    await openRepository(screen, folderName);
    await saveIdentity(screen);
    await screen.getByTestId(`repo.status.add.${fileName}`).tap();
    await screen.getByTestId(`repo.status.unstage.${fileName}`).waitFor();

    await screen.getByTestId('repo.commit-message').fill('note-1');
    await screen.getByTestId('repo.commit').tap();

    await expect(screen.getByTestId('repo.status.empty')).toHaveText('変更はありません');
  });
});
