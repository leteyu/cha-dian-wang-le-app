/**
 * 应用内法律文本（隐私政策 / 用户协议）。
 * 上架华为应用市场（AppGallery）要求：首次启动展示隐私政策摘要并取得用户同意，
 * 且在应用内可随时查阅完整文本。本文件为纯文本常量，不依赖任何网络或系统权限。
 */

export const PRIVACY_POLICY_VERSION: string = '2026-12-19';
export const PRIVACY_POLICY_TITLE: string = '差点忘了 隐私政策';
export const USER_AGREEMENT_TITLE: string = '差点忘了 用户协议';
export const PRIVACY_CONTACT_EMAIL: string = 'chadianwang@example.com';

export interface LegalSection {
  heading: string;
  body: string;
}

export const PRIVACY_POLICY_SECTIONS: LegalSection[] = [
  {
    heading: '一、我们如何对待你的信息',
    body: '「差点忘了」（包名 com.chadianwang.reminder，以下简称“本应用”）是一款本机运行的学习任务与考试提醒工具。' +
      '本应用没有自建服务器，不设账号体系，不会把你的任务、课程、成绩、登录凭证或使用记录上传给开发者或任何第三方。' +
      '你在本应用中创建和同步的全部数据只保存在你的设备本地。'
  },
  {
    heading: '二、本机保存的信息',
    body: '1. 任务与设置：你手工添加的任务、学习通同步得到的作业 / 考试 / 章节任务标题、课程名、起止时间、进度、' +
      '任务链接，以及提醒、主题、同步间隔等设置，保存在系统 Preferences 本地文件中，用于在设备上展示和提醒。\n' +
      '2. 每日记录：最近 90 天的任务完成统计（数量与进度），仅保存在本机，用于首页进度展示。\n' +
      '3. 备份文件：只有你主动点击“导出备份”时，才会通过系统文件选择器把上述数据写入你指定位置；本应用不会自动上传或分享备份。'
  },
  {
    heading: '三、学习通（超星）账号与登录信息',
    body: '1. 本应用提供“学习通直连同步”功能：在你主动点击登录后，通过学习通官方 HTTPS 页面（passport2.chaoxing.com 等）' +
      '由你本人在官方页面完成账号密码、短信验证码、扫码或滑块验证。本应用不读取、不存储、不代填你的学习通账号密码，' +
      '也不会绕过官方的人机验证或风控限制。\n' +
      '2. 登录成功后，学习通返回的会话 Cookie 仅保存在应用内存中用于本次同步。' +
      '只有你主动开启“记住登录用于后台同步”时，Cookie 才会写入 HarmonyOS 系统安全资产库（Asset Store），用于后台静默同步；' +
      '该数据不会写入普通备份文件，你可以随时在设置中关闭或断开连接将其清除。\n' +
      '3. 同步时本应用会访问学习通官方域名（chaoxing.com / xuexitong.com）下的课程、作业、章节、考试列表页面，' +
      '仅用于读取你自己的待办任务信息；数据不经过任何第三方中转。'
  },
  {
    heading: '四、系统权限说明',
    body: '1. 网络权限（ohos.permission.INTERNET）：仅在连接学习通官方 HTTPS 服务同步任务时使用。\n' +
      '2. 提醒权限（ohos.permission.PUBLISH_AGENT_REMINDER）与通知权限：用于每日学习提醒、截止前提醒和新任务通知，全部在本机生成。\n' +
      '3. 日历读写权限（ohos.permission.READ_CALENDAR / WRITE_CALENDAR）：仅在你主动点击“导出考试日历”时申请，' +
      '用于把考试安排写入系统日历并避免重复创建。\n' +
      '4. 后台任务（WorkScheduler）：仅在你主动开启“自动静默同步 + 记住登录”后，由系统调度执行延迟同步。\n' +
      '以上权限均不会在未经你同意隐私政策前申请；你可以随时在系统设置中关闭。'
  },
  {
    heading: '五、第三方服务',
    body: '本应用不集成广告、统计、崩溃上报或推送 SDK。学习通（超星）官方服务由第三方独立运营，' +
      '你在其页面上的登录与操作同时受学习通自身的隐私政策与用户协议约束。'
  },
  {
    heading: '六、你的权利',
    body: '1. 查阅与更正：你可以在应用内查看、编辑、完成或删除任意任务。\n' +
      '2. 导出：设置 → 备份与数据 → 导出备份，可将全部本机数据导出为 JSON 文件。\n' +
      '3. 删除：设置 → 备份与数据 → 恢复出厂设置，可一键清除本机全部任务、设置与记录；' +
      '“断开学习通”会同时清除内存会话与系统安全资产库中的登录态。\n' +
      '4. 撤回同意：卸载本应用即可清除全部本机数据；撤回隐私政策同意可通过卸载应用实现。'
  },
  {
    heading: '七、未成年人保护',
    body: '本应用面向学生与学习者。若你是未满 14 周岁的未成年人，请在监护人陪同下阅读本政策并使用本应用。' +
      '本应用不主动收集任何可识别个人身份的信息。'
  },
  {
    heading: '八、政策更新与联系方式',
    body: '本政策更新时，我们会在应用内以弹窗形式重新征求你的同意，并更新版本日期。' +
      '如对本政策有任何疑问或建议，请联系：' + PRIVACY_CONTACT_EMAIL + '。'
  }
];

export const USER_AGREEMENT_SECTIONS: LegalSection[] = [
  {
    heading: '一、服务内容',
    body: '「差点忘了」是一款运行在 HarmonyOS 设备上的学习任务管理工具，提供任务记录、卡包 / 票卡视图、' +
      '本机提醒、考试日历导出，以及可选的“学习通直连同步”功能。本应用不是学习通（超星）官方应用，' +
      '与学习通运营方无隶属或合作关系。'
  },
  {
    heading: '二、账号与第三方平台',
    body: '1. 本应用无需注册账号。使用同步功能时，你需自行拥有合法的学习通账号，并在学习通官方页面由本人完成登录与验证。\n' +
      '2. 本应用不代你提交任何作业、考试或讨论内容，也不提供任何绕过验证码、风控或学术诚信规则的能力。\n' +
      '3. 因学习通页面结构、接口或风控策略调整导致同步失败、任务信息不完整或链接失效的，本应用会尽力兼容但不作保证。'
  },
  {
    heading: '三、使用规范',
    body: '你承诺不利用本应用从事任何违反法律法规或学习通平台规则的行为，包括但不限于：批量抓取他人数据、' +
      '干扰第三方服务正常运行、将同步所得信息用于商业用途。'
  },
  {
    heading: '四、数据与备份',
    body: '本应用的数据仅保存在你的设备本地，请自行通过“导出备份”功能做好数据备份。' +
      '因卸载应用、清除系统数据、设备损坏或恢复出厂设置造成的数据丢失，开发者不承担责任。'
  },
  {
    heading: '五、免责声明',
    body: '本应用按“现状”提供。任务提醒依赖系统通知与后台调度能力，可能因系统省电策略、权限关闭或设备状态而延迟或未触发；' +
      '请勿将本应用作为考试、作业截止时间的唯一依据。'
  },
  {
    heading: '六、知识产权',
    body: '本应用的界面、代码与文案归开发者所有；学习通（超星）相关的名称、页面与内容归其权利人所有。'
  },
  {
    heading: '七、协议变更与联系',
    body: '本协议更新时会在应用内重新提示。如对协议有疑问，请联系：' + PRIVACY_CONTACT_EMAIL + '。'
  }
];

export function legalDocTitle(kind: string): string {
  return kind === 'privacy' ? PRIVACY_POLICY_TITLE : USER_AGREEMENT_TITLE;
}

export function legalDocSections(kind: string): LegalSection[] {
  return kind === 'privacy' ? PRIVACY_POLICY_SECTIONS : USER_AGREEMENT_SECTIONS;
}

export function legalDocIntro(kind: string): string {
  if (kind === 'privacy') {
    return '更新日期：' + PRIVACY_POLICY_VERSION + '\n生效日期：' + PRIVACY_POLICY_VERSION +
      '\n\n本应用高度重视你的个人信息保护。请在使用前仔细阅读以下内容，了解我们如何在本机处理你的信息。';
  }
  return '更新日期：' + PRIVACY_POLICY_VERSION + '\n生效日期：' + PRIVACY_POLICY_VERSION +
    '\n\n欢迎使用「差点忘了」。使用本应用即表示你已阅读并同意以下条款。';
}
