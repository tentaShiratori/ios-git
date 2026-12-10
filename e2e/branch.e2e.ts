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

test.describe('ブランチの作成と切り替え', () => {
  test.beforeEach(async ({ app, device }) => {
    await resetApp(app, device);
  });

  test('作成するとそのブランチが現在になる', async ({ device, screen }) => {
    await createRepository(screen, folderName);
    seedFile(device.unstable_raw.deviceId, folderName, 'alpha\n');
    await openRepository(screen, folderName);
    await saveIdentity(screen);
    await commitStaged(screen, 'note-1');

    await screen.getByTestId('repo.screen.branches').tap();
    await screen.getByTestId('repo.branch.name').fill('topic');
    await screen.getByTestId('repo.branch.create').tap();

    await expect(screen.getByTestId('repo.branch.topic')).toHaveText('topic');
    await expect(screen.getByTestId('repo.branch.current.topic')).toHaveText('現在');
  });

  test('切り替えると履歴がそのブランチに戻る', async ({ app, device, screen }) => {
    await createRepository(screen, folderName);
    seedFile(device.unstable_raw.deviceId, folderName, 'main\n');
    await openRepository(screen, folderName);
    await saveIdentity(screen);
    await commitStaged(screen, 'on-main');
    await screen.getByTestId('repo.screen.branches').tap();
    await screen.getByTestId('repo.branch.name').fill('topic');
    await screen.getByTestId('repo.branch.create').tap();
    await screen.getByTestId('repo.branch.current.topic').waitFor();
    seedFile(device.unstable_raw.deviceId, folderName, 'topic\n');
    await app.open();
    await openRepository(screen, folderName);
    await commitStaged(screen, 'on-topic');
    await screen.getByTestId('repo.screen.log').tap();
    await screen.getByTestId('repo.log.entry.on-topic').waitFor();
    await screen.getByTestId('repo.screen.branches').tap();

    await screen.getByTestId('repo.branch.switch.main').tap();
    await screen.getByTestId('repo.branch.current.main').waitFor();
    await screen.getByTestId('repo.screen.log').tap();

    await expect(screen.getByTestId('repo.log.entry.on-main')).toHaveText('on-main');
    await expect(screen.getByTestId('repo.log.entry.on-topic')).not.toBeVisible();
  });
});
