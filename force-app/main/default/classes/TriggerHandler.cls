public abstract class TriggerHandler {
  private static Map<String, Integer> maxLoopCountByTrigger = new Map<String, Integer>();
  private static Map<String, Integer> loopCountByTrigger = new Map<String, Integer>();
  private static Set<String> bypassedTriggers = new Set<String>();

  private String triggerKey;

  /**
   * Creates a handler bound to its trigger-control metadata record.
   *
   * @param sourceTriggerKey Custom Metadata developer name for the trigger.
   */
  protected TriggerHandler(String sourceTriggerKey) {
    triggerKey = sourceTriggerKey;
  }

  /**
   * Dispatches the active Salesforce trigger context unless metadata disables it.
   */
  public void run() {
    if (!Trigger.isExecuting) {
      throw new TriggerHandlerException(
        'A trigger handler can only run during trigger execution.'
      );
    }

    if (
      !ProvisioningTriggerControl.isEnabled(triggerKey) ||
      isBypassed(triggerKey)
    ) {
      return;
    }

    incrementLoopCount();
    switch on Trigger.operationType {
      when BEFORE_INSERT {
        beforeInsert();
      }
      when BEFORE_UPDATE {
        beforeUpdate();
      }
      when BEFORE_DELETE {
        beforeDelete();
      }
      when AFTER_INSERT {
        afterInsert();
      }
      when AFTER_UPDATE {
        afterUpdate();
      }
      when AFTER_DELETE {
        afterDelete();
      }
      when AFTER_UNDELETE {
        afterUndelete();
      }
    }
  }

  /**
   * Sets a per-transaction maximum number of executions for this trigger.
   *
   * @param maximum Allowed executions before subsequent runs fail.
   */
  public void setMaxLoopCount(Integer maximum) {
    if (maximum == null || maximum < 0) {
      throw new TriggerHandlerException(
        'The maximum trigger execution count must be zero or greater.'
      );
    }
    maxLoopCountByTrigger.put(triggerKey, maximum);
  }

  /**
   * Removes the execution limit and counter for this trigger.
   */
  public void clearMaxLoopCount() {
    maxLoopCountByTrigger.remove(triggerKey);
    loopCountByTrigger.remove(triggerKey);
  }

  /**
   * Bypasses a trigger handler for the remainder of the transaction or until cleared.
   *
   * @param sourceTriggerKey Custom Metadata developer name for the trigger.
   */
  public static void bypass(String sourceTriggerKey) {
    validateTriggerKey(sourceTriggerKey);
    bypassedTriggers.add(sourceTriggerKey);
  }

  /**
   * Clears a previously registered trigger bypass.
   *
   * @param sourceTriggerKey Custom Metadata developer name for the trigger.
   */
  public static void clearBypass(String sourceTriggerKey) {
    bypassedTriggers.remove(sourceTriggerKey);
  }

  /**
   * Checks whether a trigger handler is bypassed.
   *
   * @param sourceTriggerKey Custom Metadata developer name for the trigger.
   * @return True when the trigger handler is bypassed.
   */
  public static Boolean isBypassed(String sourceTriggerKey) {
    return bypassedTriggers.contains(sourceTriggerKey);
  }

  /**
   * Clears all trigger-handler bypasses for the current transaction.
   */
  public static void clearAllBypasses() {
    bypassedTriggers.clear();
  }

  /**
   * Increments the configured execution counter and throws when its limit is exceeded.
   */
  private void incrementLoopCount() {
    if (!maxLoopCountByTrigger.containsKey(triggerKey)) {
      return;
    }

    Integer count = loopCountByTrigger.get(triggerKey);
    count = count == null ? 1 : count + 1;
    loopCountByTrigger.put(triggerKey, count);
    if (count > maxLoopCountByTrigger.get(triggerKey)) {
      throw new TriggerHandlerException(
        'Maximum trigger execution count of ' +
          String.valueOf(maxLoopCountByTrigger.get(triggerKey)) +
          ' exceeded for ' +
          triggerKey +
          '.'
      );
    }
  }

  /**
   * Ensures a trigger-control developer name is provided.
   *
   * @param sourceTriggerKey Custom Metadata developer name for the trigger.
   */
  private static void validateTriggerKey(String sourceTriggerKey) {
    if (String.isBlank(sourceTriggerKey)) {
      throw new TriggerHandlerException('A trigger-control key is required.');
    }
  }

  /** Handles before-insert records for the trigger's object. */
  protected virtual void beforeInsert() {
  }

  /** Handles before-update records for the trigger's object. */
  protected virtual void beforeUpdate() {
  }

  /** Handles before-delete records for the trigger's object. */
  protected virtual void beforeDelete() {
  }

  /** Handles after-insert records for the trigger's object. */
  protected virtual void afterInsert() {
  }

  /** Handles after-update records for the trigger's object. */
  protected virtual void afterUpdate() {
  }

  /** Handles after-delete records for the trigger's object. */
  protected virtual void afterDelete() {
  }

  /** Handles after-undelete records for the trigger's object. */
  protected virtual void afterUndelete() {
  }

  /** Represents an invalid trigger-handler invocation or configuration. */
  public class TriggerHandlerException extends Exception {
  }
}
