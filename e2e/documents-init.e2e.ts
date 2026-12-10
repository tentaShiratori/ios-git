import { expect, test } from 'e2e';
import { createRepository, folderName, openRepository, resetApp } from './support.ts';

test.describe('フォルダ作成と git init', () => {
  test.beforeEach(async ({ app, device }) => {
    await resetApp(app, device);
  });

  test('新規フォルダが git として一覧に出る', async ({ screen }) => {
    await createRepository(screen, folderName);

    await expect(screen.getByTestId(`documents.folder.${folderName}`)).toHaveText(folderName);
    await expect(screen.getByTestId(`documents.folder-caption.${folderName}`)).toHaveText('git');
  });

  test('開くとコミット前はブランチが無い', async ({ screen }) => {
    await createRepository(screen, folderName);
    await openRepository(screen, folderName);

    await screen.getByTestId('repo.screen.branches').tap();

    await expect(screen.getByTestId('repo.branch.head')).toHaveText('HEAD はブランチを指していません');
    await expect(screen.getByTestId('repo.branch.empty')).toHaveText('ブランチはありません');
  });
});
