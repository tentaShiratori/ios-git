import { expect, test } from 'e2e';
import {
  commitStaged,
  createRepository,
  folderName,
  openRepository,
  resetApp,
  saveIdentity,
  seedFile,
} from './support.ts';

test.describe('diff', () => {
  test.beforeEach(async ({ app, device }) => {
    await resetApp(app, device);
  });

  test('作業ツリーとインデックスの差分に変更が出る', async ({ app, device, screen }) => {
    await createRepository(screen, folderName);
    seedFile(device.unstable_raw.deviceId, folderName, 'alpha\n');
    await openRepository(screen, folderName);
    await saveIdentity(screen);
    await commitStaged(screen, 'note-1');
    seedFile(device.unstable_raw.deviceId, folderName, 'beta\n');
    await app.open();
    await openRepository(screen, folderName);

    await screen.getByTestId('repo.screen.diff').tap();

    await expect(screen.getByTestId('repo.diff.text')).toContainText('note.txt');
    await expect(screen.getByTestId('repo.diff.text')).toContainText('beta');
  });
});
