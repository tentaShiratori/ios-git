import { expect, test } from 'e2e';
import {
  commitStaged,
  createRepository,
  fileName,
  folderName,
  openRepository,
  resetApp,
  saveIdentity,
  seedFile,
} from './support.ts';

test.describe('add と unstage', () => {
  test.beforeEach(async ({ app, device }) => {
    await resetApp(app, device);
  });

  test('add するとステージ済みになる', async ({ device, screen }) => {
    await createRepository(screen, folderName);
    seedFile(device.unstable_raw.deviceId, folderName, 'alpha\n');
    await openRepository(screen, folderName);
    await screen.getByTestId(`repo.status.caption.${fileName}`).waitFor();

    await screen.getByTestId(`repo.status.add.${fileName}`).tap();

    await expect(screen.getByTestId(`repo.status.caption.${fileName}`)).toHaveText('ステージ済み');
  });

  test('unstage しても作業ツリーの変更は残る', async ({ app, device, screen }) => {
    await createRepository(screen, folderName);
    seedFile(device.unstable_raw.deviceId, folderName, 'alpha\n');
    await openRepository(screen, folderName);
    await saveIdentity(screen);
    await commitStaged(screen, 'note-1');
    seedFile(device.unstable_raw.deviceId, folderName, 'beta\n');
    await app.open();
    await openRepository(screen, folderName);
    await screen.getByTestId(`repo.status.add.${fileName}`).tap();
    await screen.getByTestId(`repo.status.unstage.${fileName}`).waitFor();

    await screen.getByTestId(`repo.status.unstage.${fileName}`).tap();

    await expect(screen.getByTestId(`repo.status.path.${fileName}`)).toHaveText(fileName);
    await expect(screen.getByTestId(`repo.status.caption.${fileName}`)).toHaveText('未ステージの変更');
  });
});
