import { expect, test } from 'e2e';
import { resetApp } from './support.ts';

const token = 'e2e-fixture-token';

test.describe('PAT の保存と削除', () => {
  test.beforeEach(async ({ app, device }) => {
    await resetApp(app, device);
  });

  test('保存すると保存済みだけになり、起動し直しても残る', async ({ app, screen }) => {
    await screen.getByTestId('documents.settings').tap();
    await screen.getByTestId('settings.pat').fill(token);
    await screen.getByTestId('settings.save').tap();
    await screen.getByTestId('settings.saved').waitFor();

    await app.open();
    await screen.getByTestId('documents.settings').tap();

    await expect(screen.getByTestId('settings.saved')).toHaveText('保存済み');
    await expect(screen.getByTestId('settings.pat')).not.toBeVisible();
    await expect(screen.getByText(token)).not.toBeVisible();
  });

  test('削除すると入力欄に戻る', async ({ app, screen }) => {
    await screen.getByTestId('documents.settings').tap();
    await screen.getByTestId('settings.pat').fill(token);
    await screen.getByTestId('settings.save').tap();
    await screen.getByTestId('settings.saved').waitFor();

    await screen.getByTestId('settings.delete').tap();
    await screen.getByTestId('settings.delete.confirm').tap();
    await screen.getByTestId('settings.pat').waitFor();

    await app.open();
    await screen.getByTestId('documents.settings').tap();

    await expect(screen.getByTestId('settings.pat')).toBeVisible();
    await expect(screen.getByTestId('settings.saved')).not.toBeVisible();
  });
});
