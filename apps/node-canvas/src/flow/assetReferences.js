export function candidateSource(candidate) {
  const match = String(candidate.url || '').match(/\/api\/history\/([A-Za-z0-9_-]+)\/([A-Za-z0-9_.-]+)/);
  return {
    fileId: candidate.id || '', workflowId: candidate.workflowId || '',
    historyId: candidate.historyId || (match && match[1]) || '',
    file: candidate.file || (match && match[2]) || '',
    ...(candidate.provenance?{provenance:candidate.provenance}:{})
  };
}

