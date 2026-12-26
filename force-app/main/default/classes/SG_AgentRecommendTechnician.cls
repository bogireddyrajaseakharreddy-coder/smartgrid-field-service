/** Agentforce-ready, read-only action. It ranks technicians but cannot assign them. */
public with sharing class SG_AgentRecommendTechnician {
    public class Input {
        @InvocableVariable(label='Work Order ID' required=true) public Id workOrderId;
    }
    public class Output {
        @InvocableVariable(label='Recommendation') public String recommendation;
    }
    @InvocableMethod(label='Recommend SmartGrid Technician' description='Ranks the top three technicians for a job. A dispatcher must approve the assignment in the workspace.' category='SmartGrid')
    public static List<Output> run(List<Input> inputs) {
        SG_Access.requireDispatcher();
        List<Output> result = new List<Output>();
        for (Input i : inputs) {
            List<String> lines = new List<String>();
            for (SG_TechnicianMatcher.Candidate c : SG_TechnicianMatcher.rank(i.workOrderId)) {
                if (c.eligible && lines.size() < 3) lines.add(c.name + ' (' + c.score + '/100): ' + String.join(c.reasons, ', '));
            }
            Output o = new Output();
            o.recommendation = lines.isEmpty() ? 'No eligible technician was found.' : String.join(lines, '\n') + '\nA dispatcher must approve the assignment.';
            result.add(o);
        }
        return result;
    }
}
