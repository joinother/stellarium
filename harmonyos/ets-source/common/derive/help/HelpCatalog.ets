// 帮助中心的离线任务目录。
//
// 这里只放稳定的任务 ID、文案 key 和面板入口，不包含 UI 状态或业务调用。
// 步骤只说明用户在界面上怎么做；面板入口仅做只读导航，不自动修改时间、地点、
// 观测计划或记录。

export interface HelpPanelAction {
  panel: string
  panelKey: string
  // 图层面板可直接落到指定页签（天空=0、地景=4、文化=5）。
  layerTab?: number
}

export interface HelpTaskDefinition {
  id: string
  titleKey: string
  summaryKey: string
  stepKeys: string[]
  panelActions: HelpPanelAction[]
}

export const HELP_TASKS: HelpTaskDefinition[] = [
  {
    id: 'sky-controls',
    titleKey: 'help_controls_title',
    summaryKey: 'help_controls_summary',
    stepKeys: [
      'help_controls_step_1',
      'help_controls_step_2',
      'help_controls_step_3',
      'help_controls_step_4',
      'help_controls_step_5',
      'help_controls_step_6'
    ],
    panelActions: []
  },
  {
    id: 'find-object',
    titleKey: 'help_find_title',
    summaryKey: 'help_find_summary',
    stepKeys: [
      'help_find_step_1',
      'help_find_step_2',
      'help_find_step_3',
      'help_find_step_4'
    ],
    panelActions: [
      { panel: 'search', panelKey: 'help_panel_search' }
    ]
  },
  {
    id: 'time-place',
    titleKey: 'help_time_title',
    summaryKey: 'help_time_summary',
    stepKeys: [
      'help_time_step_1',
      'help_time_step_2',
      'help_time_step_3',
      'help_time_step_4'
    ],
    panelActions: [
      { panel: 'time', panelKey: 'help_panel_time' },
      { panel: 'place', panelKey: 'help_panel_place' }
    ]
  },
  {
    id: 'tonight-calendar',
    titleKey: 'help_tonight_title',
    summaryKey: 'help_tonight_summary',
    stepKeys: [
      'help_tonight_step_1',
      'help_tonight_step_2',
      'help_tonight_step_3',
      'help_tonight_step_4'
    ],
    panelActions: [
      { panel: 'calendar', panelKey: 'help_panel_calendar' }
    ]
  },
  {
    id: 'chinese-sky-culture',
    titleKey: 'help_culture_title',
    summaryKey: 'help_culture_summary',
    stepKeys: [
      'help_culture_step_1',
      'help_culture_step_2',
      'help_culture_step_3',
      'help_culture_step_4'
    ],
    panelActions: [
      { panel: 'layers', panelKey: 'help_panel_sky_culture', layerTab: 5 }
    ]
  },
  {
    id: 'observing-conditions',
    titleKey: 'help_conditions_title',
    summaryKey: 'help_conditions_summary',
    stepKeys: [
      'help_conditions_step_1',
      'help_conditions_step_2',
      'help_conditions_step_3',
      'help_conditions_step_4',
      'help_conditions_step_5',
      'help_conditions_step_6'
    ],
    panelActions: [
      { panel: 'layers', panelKey: 'help_panel_layers', layerTab: 0 }
    ]
  },
  {
    id: 'landscape',
    titleKey: 'help_landscape_title',
    summaryKey: 'help_landscape_summary',
    stepKeys: [
      'help_landscape_step_1',
      'help_landscape_step_2',
      'help_landscape_step_3',
      'help_landscape_step_4',
      'help_landscape_step_5'
    ],
    panelActions: [
      { panel: 'layers', panelKey: 'help_panel_landscape', layerTab: 4 }
    ]
  },
  {
    id: 'plan-record',
    titleKey: 'help_plan_title',
    summaryKey: 'help_plan_summary',
    stepKeys: [
      'help_plan_step_1',
      'help_plan_step_2',
      'help_plan_step_3',
      'help_plan_step_4',
      'help_plan_step_5'
    ],
    panelActions: [
      { panel: 'observing', panelKey: 'help_panel_observing' }
    ]
  }
]

// 任务卡片、任务页和测试共用同一份清单；未知 ID 返回空任务，避免渲染时访问未定义对象。
const HELP_TASK_FALLBACK: HelpTaskDefinition = {
  id: '',
  titleKey: 'help_home_title',
  summaryKey: 'help_home_intro',
  stepKeys: [],
  panelActions: []
}

export function findHelpTask(taskId: string): HelpTaskDefinition {
  for (const task of HELP_TASKS) {
    if (task.id === taskId) return task
  }
  return HELP_TASK_FALLBACK
}

export function helpTaskIds(): string[] {
  return HELP_TASKS.map((task: HelpTaskDefinition): string => task.id)
}
