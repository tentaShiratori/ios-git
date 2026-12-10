import { expect, test } from 'e2e';
import {
  authorEmail,
  authorName,
  commitStaged,
  createRepository,
  folderName,
  openRepository,
  resetApp,
  saveIdentity,
  seedFile,
} from './support.ts';

test.describe('log', () => {
  test.beforeEach(async ({ app, device }) => {
    await resetApp(app, device);
  });

  test('コミットが無いと履歴がありません', async ({ screen }) => {
    await createRepository(screen, folderName);
    await openRepository(screen, folderName);

    await screen.getByTestId('repo.screen.log').tap();

    await expect(screen.getByTestId('repo.log.empty')).toHaveText('履歴がありません');
  });

  test('件名と著者が履歴に出る', async ({ device, screen }) => {
    await createRepository(screen, folderName);
    seedFile(device.unstable_raw.deviceId, folderName, 'alpha\n');
    await openRepository(screen, folderName);
    await saveIdentity(screen);
    await commitStaged(screen, 'note-1');

    await screen.getByTestId('repo.screen.log').tap();

    await expect(screen.getByTestId('repo.log.entry.note-1')).toHaveText('note-1');
    await expect(screen.getByTestId('repo.log.author.note-1')).toHaveText(
      `${authorName} <${authorEmail}>`,
    );
  });
});
