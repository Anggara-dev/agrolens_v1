// Menyusun scene Scan AR (menu AgroLens > Buat Scene Scan AR, atau batchmode:
// Unity.exe -batchmode -projectPath <proyek> -executeMethod AgroLens.AR.EditorTools.AgroSceneBuilder.BuildFromCommandLine -quit).
// Scene berisi AR Session, XR Origin + kamera AR, dan objek AgroBridge + AgroScan. HUD dibangun lewat kode saat berjalan.
using System.Linq;
using Unity.XR.CoreUtils;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.EventSystems;
using UnityEngine.InputSystem;
using UnityEngine.InputSystem.UI;
using UnityEngine.InputSystem.XR;
using UnityEngine.SceneManagement;
using UnityEngine.XR.ARFoundation;

namespace AgroLens.AR.EditorTools
{
    public static class AgroSceneBuilder
    {
        public const string ScenePath = "Assets/AgroLens/Scenes/AgroScanAR.unity";

        [MenuItem("AgroLens/Buat Scene Scan AR")]
        public static void Build()
        {
            if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo()) return; // jangan buang perubahan scene yang terbuka
            var scene = EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);

            var session = new GameObject("AR Session");
            session.AddComponent<ARSession>();
            session.AddComponent<ARInputManager>();

            var originGo = new GameObject("XR Origin");
            var origin = originGo.AddComponent<XROrigin>();
            var offset = new GameObject("Camera Offset");
            offset.transform.SetParent(originGo.transform, false);

            var camGo = new GameObject("AR Camera") { tag = "MainCamera" };
            camGo.transform.SetParent(offset.transform, false);
            var cam = camGo.AddComponent<Camera>();
            cam.clearFlags = CameraClearFlags.SolidColor;
            cam.backgroundColor = Color.black;
            cam.nearClipPlane = 0.05f;
            cam.farClipPlane = 30f;
            var camMgr = camGo.AddComponent<ARCameraManager>();
            camMgr.autoFocusRequested = true;
            camGo.AddComponent<ARCameraBackground>();
            var pose = camGo.AddComponent<TrackedPoseDriver>();
            pose.positionInput = new InputActionProperty(new InputAction("Posisi", InputActionType.Value, "<HandheldARInputDevice>/devicePosition"));
            pose.rotationInput = new InputActionProperty(new InputAction("Rotasi", InputActionType.Value, "<HandheldARInputDevice>/deviceRotation"));
            pose.trackingType = TrackedPoseDriver.TrackingType.RotationAndPosition;
            pose.updateType = TrackedPoseDriver.UpdateType.UpdateAndBeforeRender;

            origin.Camera = cam;
            origin.CameraFloorOffsetObject = offset;
            var raycaster = originGo.AddComponent<ARRaycastManager>();
            originGo.AddComponent<ARAnchorManager>();
            originGo.AddComponent<ARPlaneManager>(); // bidang untuk raycast (tanpa visual)
            var points = originGo.AddComponent<ARPointCloudManager>(); // titik fitur: kedalaman tanaman untuk label (tanpa visual)

            var light = new GameObject("Directional Light").AddComponent<Light>();
            light.type = LightType.Directional;
            light.transform.rotation = Quaternion.Euler(50, -30, 0);

            var es = new GameObject("EventSystem");
            es.AddComponent<EventSystem>();
            es.AddComponent<InputSystemUIInputModule>().AssignDefaultActions();

            new GameObject("AgroBridge").AddComponent<AgroBridge>();

            var app = new GameObject("AgroScan");
            var streamer = app.AddComponent<FrameStreamer>();
            streamer.cameraManager = camMgr;
            var ctl = app.AddComponent<ScanController>();
            ctl.arCamera = cam;
            ctl.raycaster = raycaster;
            ctl.pointClouds = points;
            ctl.anchors = originGo.GetComponent<ARAnchorManager>();
            ctl.streamer = streamer;

            System.IO.Directory.CreateDirectory("Assets/AgroLens/Scenes");
            EditorSceneManager.SaveScene(scene, ScenePath);

            // scene ini menjadi scene pertama (dimuat flutter_unity_widget / build Android)
            var others = EditorBuildSettings.scenes.Where(s => s.path != ScenePath).Select(s => new EditorBuildSettingsScene(s.path, false));
            EditorBuildSettings.scenes = new[] { new EditorBuildSettingsScene(ScenePath, true) }.Concat(others).ToArray();

            ConfigurePlayer();
            AssetDatabase.SaveAssets();
            Debug.Log("[AgroLens] Scene Scan AR disimpan: " + ScenePath);
        }

        /// <summary>Identitas aplikasi dan orientasi tegak (layar Scan di aplikasi AgroLens tegak).</summary>
        static void ConfigurePlayer()
        {
            PlayerSettings.companyName = "Kelompok 404 not Found";
            PlayerSettings.productName = "AgroLens Scan AR";
            PlayerSettings.SetApplicationIdentifier(UnityEditor.Build.NamedBuildTarget.Android, "com.agrolens.scanar");
            PlayerSettings.defaultInterfaceOrientation = UIOrientation.Portrait;
        }

        public static void BuildFromCommandLine()
        {
            Build();
            Debug.Log("[AgroLens] selesai");
        }
    }
}
