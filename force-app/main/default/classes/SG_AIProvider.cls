/** Lets the app swap rules, an external model or Agentforce without changing its callers. */
public interface SG_AIProvider {
    SG_AIResult run(SG_AIRequest request);
}
