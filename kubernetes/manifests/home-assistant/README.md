# Home Assistant

Managed by a Flux Kustomization, using manifests derived from `helm template`
of the previously declared Home Assistant chart version. The application image
remains `2026.12.3`, as rendered by chart `0.3.98`.

The single-replica StatefulSet retains the existing workload name and service.
Both the application and configuration init container
mount `home-assistant-data-truenas` at `/config`. This is a 10Gi RWO claim on
`truenas-nvme-retain`; no NFS claim is mounted or declared.

The original selector is preserved. The legacy NFS `volumeClaimTemplates` have
been removed so the StatefulSet cannot recreate the retired PVC. Removing an
immutable claim template requires replacing the StatefulSet object once; orphan
its pod rather than deleting it. Kustomize labels apply to resource metadata only,
not selectors or templates.

The generated ConfigMaps seed missing configuration files only. Existing copied
configuration, including reverse-proxy settings, is not overwritten. ConfigMap
name hashes trigger a rollout when the seed configuration or init script changes.

## Helm and storage cutover

These repository changes do not copy data or perform the operational handoff.
Prepare that handoff before allowing the parent Flux application to reconcile
the new revision:

1. Suspend the parent `app-of-apps` Kustomization, then the existing Home
   Assistant HelmRelease, and protect the release from the parent's pruning
   before replacing its Git definition. Export
   the current Helm values/manifests and keep a tested backup and rollback path:

   ```bash
   flux suspend kustomization app-of-apps -n flux-system
   flux suspend helmrelease home-assistant -n home-assistant
   kubectl annotate helmrelease home-assistant -n home-assistant \
     kustomize.toolkit.fluxcd.io/prune=disabled --overwrite
   ```

   Leave this HelmRelease suspended and present in the cluster. Do not delete it,
   resume it or run `helm uninstall`: Helm could uninstall the resources being
   transferred, including the new PVC. The live prune annotation protects it
   when the parent applies the new Git definition. Keep the parent suspended
   until the merged revision is available: reconciling the old revision can
   remove the live protection annotation. Existing child Kustomizations are not
   suspended by pausing the parent.
2. Stop the old StatefulSet and wait for its pod to terminate. Complete the final
   application-consistent copy into the new TrueNAS dataset, including hidden
   files, ownership and the SQLite database if used. Confirm the PVC is Bound and
   the copied configuration is present.
3. If the live StatefulSet still has the legacy `volumeClaimTemplates`, replace
   its controller object once, leaving the pod intact:

   ```bash
   kubectl delete sts home-assistant -n home-assistant \
     --cascade=orphan --wait=true
   ```

   Immediately apply the new manifests to recreate the StatefulSet and adopt
   its orphaned pod. Use the same server-side field manager as Flux for the
   manual handoff. Overriding field conflicts is intentional here, only after
   Helm has been suspended:

   ```bash
   kubectl apply --server-side --dry-run=server \
     --field-manager=kustomize-controller --force-conflicts \
     -k kubernetes/manifests/home-assistant
   kubectl apply --server-side \
     --field-manager=kustomize-controller --force-conflicts \
     -k kubernetes/manifests/home-assistant
   kubectl rollout status sts/home-assistant -n home-assistant --timeout=240s
   ```

   This runs one pod using TrueNAS. The one-time controller replacement does not
   delete either claim or its data.
4. Merge the repository changes. Refresh the Git source while the parent is
   still suspended and confirm its artifact includes the merged commit before
   resuming the parent. The parent Flux Kustomization creates the new
   Home Assistant Kustomization, which adopts the manually applied resources.
   Reconcile the parent, then the child once it exists:

   ```bash
   flux reconcile source git workspace -n flux-system
   kubectl get gitrepository workspace -n flux-system \
     -o jsonpath='{.status.artifact.revision}{"\n"}'
   # Only continue after confirming the merged revision above.
   flux resume kustomization app-of-apps -n flux-system
   flux reconcile kustomization app-of-apps -n flux-system
   flux reconcile kustomization home-assistant -n flux-system
   ```

5. Check that the StatefulSet is ready,
   and verify integrations, Zigbee, Bluetooth, history and reverse-proxy access.
   Test the independent TrueNAS backup/restore before removing old storage.

## Retiring the old Home Assistant storage

After verifying that the ready pod mounts TrueNAS at `/config` and no pod uses
the old claim, remove only these Kubernetes objects:

```bash
kubectl delete pvc home-assistant-home-assistant-0 -n home-assistant
kubectl delete pv pv-home-assistant-data-nfs
```

First ensure the legacy claim template is absent from both Git and the live
StatefulSet, as described above. Otherwise its controller can recreate the PVC.
The old PV uses `Retain`: deleting its Kubernetes object does not erase
`/data/kubernetes-retain/homeassistant-data` on the NFS server. Any later
filesystem cleanup is a separate operation.

## Local validation

From the repository root, using WSL:

```powershell
wsl -- kubectl kustomize kubernetes/manifests/home-assistant
```
