export const APP_LIBRARY_NAME = 'libstellarium.so';
export const APP_ICP_FILING_NUMBER = '新ICP备2026008516号-2A';
export const APP_ICP_FILING_URL = 'https://beian.miit.gov.cn/';
// 华为应用市场详情页。隐私政策由 AGC 协议服务按 agreementId 托管，
// 协议内容更新会生成新的 agreementId/链接，因此“关于”页不硬编码旧协议链接，
// 而是跳转应用市场详情页，让用户查看当前生效的隐私政策。
export const APPGALLERY_APP_URL = 'https://appgallery.huawei.com/app/detail?id=com.joinother.skyinstrument';

// 上游项目与本发行版的公开来源信息。上游版本随合并版本更新。
// 仅作引擎回包缺失时的兜底；正常显示引擎 STELLARIUM_PUBLIC_VERSION（getAboutInfo.upstreamVersion）。
export const UPSTREAM_STELLARIUM_VERSION = '26.4';
export const UPSTREAM_STELLARIUM_URL = 'https://stellarium.org';
export const UPSTREAM_STELLARIUM_SOURCE_URL = 'https://github.com/Stellarium/stellarium';
export const UPSTREAM_STELLARIUM_CONTRIBUTORS_URL = 'https://github.com/Stellarium/stellarium/graphs/contributors';
export const UPSTREAM_SKY_CULTURES_URL = 'https://github.com/Stellarium/stellarium/tree/master/skycultures';
// 本发行版源码与贡献者页面。仓库贡献者图可能因数据不足不可用，
// 因此“关于”页链接到提交历史，而不是 graphs/contributors。
export const DISTRIBUTION_SOURCE_URL = 'https://github.com/joinother/stellarium';
export const DISTRIBUTION_CONTRIBUTORS_URL = 'https://github.com/joinother/stellarium/commits';
export const DISTRIBUTION_LICENSE = 'GPL-2.0-or-later';
export const LOG_DOMAIN = 0x0000;
export const LOG_TAG = 'ohosQtTemplate';
