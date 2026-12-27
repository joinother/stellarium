// 小艺开放平台智能体配置。
//
// 智能体需已发布并按包名、AppID 与本应用完成关联；在真机验证前保持
// XIAOYI_ASSISTANT_ENABLED=false，帮助中心不会显示在线入口。
// agentId 不是密钥，但属于环境配置，按构建替换；留空时入口同样隐藏。
// 首期不向 FunctionComponent 传递 queryText，也不附带位置、时间或观测记录。
export const XIAOYI_AGENT_ID: string = 'agent1ffa09b9847a4fe09b638f39fbfb7d31'
