import {
  ObservationPlan,
  ObservationPlannerStateResponse,
  ObservationPlanTarget,
  ObservationPlanTargetSummary,
  ObservationPlansResponse
} from '../common/types/StellariumTypes'

// 观测计划域状态：多计划、一个 active；目标唯一；“已观测”状态由 C++ 从全部
// 观测记录推导后随快照返回（不持久化布尔值）。面板以 @ObjectLink 消费。
@Observed
export class ObservationPlanStore {
  plans: ObservationPlan[] = []
  activePlanId: string = ''
  loaded: boolean = false
  error: string = ''

  applyState(response: ObservationPlannerStateResponse): void {
    if (response.plans !== undefined) this.plans = response.plans
    if (response.activePlanId !== undefined) this.activePlanId = response.activePlanId
    this.loaded = response.ok === true
    this.error = response.ok === true ? '' : (response.error ?? '')
  }

  applyPlans(response: ObservationPlansResponse): void {
    if (response.plans !== undefined) this.plans = response.plans
    if (response.activePlanId !== undefined) this.activePlanId = response.activePlanId
    if (response.plan !== undefined) this.replacePlan(response.plan)
    this.loaded = response.ok === true
    this.error = response.ok === true ? '' : (response.error ?? '')
  }

  replacePlan(plan: ObservationPlan): void {
    const next: ObservationPlan[] = this.plans.map((item: ObservationPlan) => item.id === plan.id ? plan : item)
    if (!next.some((item: ObservationPlan) => item.id === plan.id)) next.push(plan)
    this.plans = next
  }

  activePlan(): ObservationPlan | null {
    for (const plan of this.plans) {
      if (plan.id === this.activePlanId) return plan
    }
    return this.plans.length > 0 ? this.plans[0] : null
  }

  planById(id: string): ObservationPlan | null {
    for (const plan of this.plans) {
      if (plan.id === id) return plan
    }
    return null
  }

  activeTargets(): ObservationPlanTarget[] {
    const plan = this.activePlan()
    return plan === null ? [] : plan.targets
  }

  target(targetKey: string): ObservationPlanTarget | null {
    for (const plan of this.plans) {
      for (const target of plan.targets) {
        if (target.targetKey === targetKey) return target
      }
    }
    return null
  }

  summaryOf(targetKey: string): ObservationPlanTargetSummary | null {
    const target = this.target(targetKey)
    return target !== null && target.summary !== undefined ? target.summary : null
  }

  observedCount(): number {
    let count = 0
    for (const target of this.activeTargets()) {
      if (target.summary !== undefined && target.summary.observed) count += 1
    }
    return count
  }
}
