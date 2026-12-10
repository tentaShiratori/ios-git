import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';

export const bundleId = 'jp.tentashiratori.ios-git';
export const folderName = 'notes';
export const fileName = 'note.txt';
export const authorName = 'Ada';
export const authorEmail = 'ada@example.test';

type Locator = {
  tap(): Promise<void>;
  fill(value: string): Promise<void>;
  waitFor(): Promise<void>;
};

type Screen = {
  getByTestId(id: string): Locator;
};

type App = {
  clearState(): Promise<void>;
  open(): Promise<void>;
};

type Device = {
  clearKeychain(): Promise<void>;
  unstable_raw: { deviceId: string };
};

export async function resetApp(app: App, device: Device): Promise<void> {
  await device.clearKeychain();
  await app.clearState();
  await app.open();
}

export function seedFile(deviceId: string, folder: string, contents: string): void {
  const container = execFileSync(
    'xcrun',
    ['simctl', 'get_app_container', deviceId, bundleId, 'data'],
    { encoding: 'utf8' },
  ).trim();
  const directory = `${container}/Documents/${folder}`;
  mkdirSync(directory, { recursive: true });
  writeFileSync(`${directory}/${fileName}`, contents);
}

export async function createRepository(screen: Screen, name: string): Promise<void> {
  await screen.getByTestId('documents.new-folder').tap();
  await screen.getByTestId('new-folder.name').fill(name);
  await screen.getByTestId('new-folder.create').tap();
  await screen.getByTestId(`documents.folder.${name}`).waitFor();
  await screen.getByTestId(`documents.folder-caption.${name}`).waitFor();
}

export async function openRepository(screen: Screen, name: string): Promise<void> {
  await screen.getByTestId(`documents.folder.${name}`).tap();
  await screen.getByTestId('repo.screen.status').waitFor();
}

export async function saveIdentity(screen: Screen): Promise<void> {
  await screen.getByTestId('repo.user-name').fill(authorName);
  await screen.getByTestId('repo.user-email').fill(authorEmail);
  await screen.getByTestId('repo.save-identity').tap();
}

/// add してからコミットし、状態が空になるまで待つ。
export async function commitStaged(screen: Screen, message: string): Promise<void> {
  await screen.getByTestId(`repo.status.add.${fileName}`).tap();
  await screen.getByTestId(`repo.status.unstage.${fileName}`).waitFor();
  await screen.getByTestId('repo.commit-message').fill(message);
  await screen.getByTestId('repo.commit').tap();
  await screen.getByTestId('repo.status.empty').waitFor();
}
