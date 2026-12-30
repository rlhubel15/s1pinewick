public with sharing class PinewickReturnSubmissionService {
    public class SubmissionResult {
        @AuraEnabled public String simulatedReference { get; set; }
        @AuraEnabled public String status { get; set; }
        @AuraEnabled public Boolean duplicate { get; set; }
    }

    @AuraEnabled
    public static SubmissionResult submit(
        Id orderSummaryId,
        List<PinewickReturnPolicyService.LineInput> lines,
        String submissionKey
    ) {
        validateRequest(orderSummaryId, lines, submissionKey);

        List<PinewickReturnPolicyService.LineView> verifiedLines =
            PinewickReturnPolicyService.recheckOrderLines(orderSummaryId, lines);
        Map<String, PinewickReturnPolicyService.LineView> verifiedByLineKey = new Map<String, PinewickReturnPolicyService.LineView>();
        for (PinewickReturnPolicyService.LineView verifiedLine : verifiedLines) {
            verifiedByLineKey.put(verifiedLine.lineKey, verifiedLine);
        }
        for (PinewickReturnPolicyService.LineInput line : lines) {
            PinewickReturnPolicyService.LineView verifiedLine = verifiedByLineKey.get(line.lineKey);
            if (verifiedLine == null || verifiedLine.eligible != true || verifiedLine.route != 'RETURN'
                || verifiedLine.requestedQuantity != line.requestedQuantity) {
                throw new AuraHandledException(System.Label.Return_Submit_Error);
            }
        }

        return persistSimulation(orderSummaryId, lines, verifiedLines, submissionKey);
    }

    @TestVisible
    private static SubmissionResult persistSimulation(
        Id orderSummaryId,
        List<PinewickReturnPolicyService.LineInput> lines,
        List<PinewickReturnPolicyService.LineView> verifiedLines,
        String submissionKey
    ) {
        validateRequest(orderSummaryId, lines, submissionKey);
        if (verifiedLines == null || verifiedLines.isEmpty()) {
            throw new AuraHandledException(System.Label.Return_Submit_Error);
        }

        Map<String, PinewickReturnPolicyService.LineView> verifiedByLineKey = new Map<String, PinewickReturnPolicyService.LineView>();
        for (PinewickReturnPolicyService.LineView verifiedLine : verifiedLines) {
            if (verifiedLine != null && String.isNotBlank(verifiedLine.lineKey)) {
                verifiedByLineKey.put(verifiedLine.lineKey, verifiedLine);
            }
        }
        for (PinewickReturnPolicyService.LineInput line : lines) {
            PinewickReturnPolicyService.LineView verifiedLine = verifiedByLineKey.get(line.lineKey);
            if (verifiedLine == null || verifiedLine.eligible != true || verifiedLine.route != 'RETURN'
                || verifiedLine.requestedQuantity != line.requestedQuantity) {
                throw new AuraHandledException(System.Label.Return_Submit_Error);
            }
        }

        String requestJson = JSON.serialize(new Map<String, Object>{
            'orderSummaryId' => String.valueOf(orderSummaryId),
            'lines' => lines
        });
        String payloadHash = EncodingUtil.convertToHex(
            Crypto.generateDigest('SHA-256', Blob.valueOf(requestJson))
        );
        Return_Submission__c existing = findBySubmissionKey(submissionKey);
        if (existing != null) {
            if (existing.Payload_Hash__c != payloadHash) {
                throw new AuraHandledException(System.Label.Return_Submit_Error);
            }
            return resultFor(existing, true);
        }

        Return_Submission__c submission = new Return_Submission__c(
            Submission_Key__c = submissionKey,
            Payload_Hash__c = payloadHash,
            Request_JSON__c = requestJson,
            Status__c = 'Simulated'
        );
        Database.SaveResult saveResult;
        try {
            saveResult = Database.insert(submission, AccessLevel.USER_MODE);
        } catch (DmlException exceptionValue) {
            Return_Submission__c concurrentSubmission = findBySubmissionKey(submissionKey);
            if (concurrentSubmission != null && concurrentSubmission.Payload_Hash__c == payloadHash) {
                return resultFor(concurrentSubmission, true);
            }
            throw new AuraHandledException(System.Label.Return_Submit_Error);
        }
        if (!saveResult.isSuccess()) {
            throw new AuraHandledException(System.Label.Return_Submit_Error);
        }

        Return_Submission__c saved = [
            SELECT Id, Name, Status__c, Payload_Hash__c
            FROM Return_Submission__c
            WHERE Id = :saveResult.getId()
            WITH USER_MODE
            LIMIT 1
        ];
        return resultFor(saved, false);
    }

    private static void validateRequest(
        Id orderSummaryId,
        List<PinewickReturnPolicyService.LineInput> lines,
        String submissionKey
    ) {
        if (orderSummaryId == null || String.isBlank(submissionKey) || submissionKey.length() > 64
            || lines == null || lines.isEmpty() || lines.size() > 2000) {
            throw new AuraHandledException(System.Label.Return_Submit_Error);
        }

        Set<String> lineKeys = new Set<String>();
        Set<String> validReasons = validReturnReasons();
        for (PinewickReturnPolicyService.LineInput line : lines) {
            if (line == null || String.isBlank(line.lineKey) || !lineKeys.add(line.lineKey)
                || line.requestedQuantity == null || line.requestedQuantity < 1
                || String.isBlank(line.reasonCode) || !validReasons.contains(line.reasonCode)) {
                throw new AuraHandledException(System.Label.Return_Submit_Error);
            }
        }
    }

    private static Return_Submission__c findBySubmissionKey(String submissionKey) {
        List<Return_Submission__c> matches = [
            SELECT Id, Name, Status__c, Payload_Hash__c
            FROM Return_Submission__c
            WHERE Submission_Key__c = :submissionKey
            WITH USER_MODE
            LIMIT 1
        ];
        return matches.isEmpty() ? null : matches[0];
    }

    private static Set<String> validReturnReasons() {
        return new Set<String>{
            'Damaged', 'Defective', 'Wrong Item', 'Wrong Quantity', 'Not Satisfied', 'Other'
        };
    }

    private static SubmissionResult resultFor(Return_Submission__c recordValue, Boolean isDuplicate) {
        SubmissionResult result = new SubmissionResult();
        result.simulatedReference = recordValue.Name;
        result.status = recordValue.Status__c;
        result.duplicate = isDuplicate;
        return result;
    }
}