import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { AppState } from '../model/AppModels';
import { todayKey } from '../common/DateUtils';

const MAX_BACKUP_BYTES: number = 5 * 1024 * 1024;

export class BackupService {
  static async save(context: common.UIAbilityContext, state: AppState): Promise<string> {
    const fileName: string = `差点忘了-备份-${todayKey()}.json`;
    const payload: string = JSON.stringify(state, null, 2);
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [fileName];
      options.fileSuffixChoices = ['JSON 备份文件|.json'];
      const uris: string[] = await documentPicker.save(options);
      if (uris.length === 0) {
        return 'cancelled';
      }
      const file: fileIo.File = fileIo.openSync(uris[0],
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, payload);
      } finally {
        fileIo.closeSync(file);
      }
      return 'saved';
    } catch (error) {
      const businessError: BusinessError = error as BusinessError;
      if (businessError.code === 13900042) {
        return 'cancelled';
      }
      throw new Error(`保存备份失败：${businessError.message}`);
    }
  }

  static async pick(context: common.UIAbilityContext): Promise<string> {
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['JSON 备份文件|.json'];
      const uris: string[] = await documentPicker.select(options);
      if (uris.length === 0) {
        return '';
      }
      const file: fileIo.File = fileIo.openSync(uris[0], fileIo.OpenMode.READ_ONLY);
      try {
        const stat: fileIo.Stat = fileIo.statSync(file.fd);
        const size: number = stat.size;
        if (size <= 0 || size > MAX_BACKUP_BYTES) {
          throw new Error('备份文件为空或超过 5MB');
        }
        const buffer: ArrayBuffer = new ArrayBuffer(size);
        const bytesRead: number = fileIo.readSync(file.fd, buffer);
        const bytes: Uint8Array = new Uint8Array(buffer, 0, bytesRead);
        return util.TextDecoder.create('utf-8').decodeToString(bytes);
      } finally {
        fileIo.closeSync(file);
      }
    } catch (error) {
      const businessError: BusinessError = error as BusinessError;
      if (businessError.code === 13900042) {
        return '';
      }
      throw new Error(`读取备份失败：${businessError.message}`);
    }
  }
}
