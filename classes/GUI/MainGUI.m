classdef MainGUI < handle
    %MainGUI VERA main GUI
    
    properties (Access = public)
        ProjectRunner Runner
        Views ViewMap
        
    end
    
    properties (Access = private)
        window
        hBox
        treeNodes
        pipelineTree
        useNativeTree
        frontTimer
        mainView
        fileMenu
        configMenu
        multiSubjectMenu
        fileMenuContent
        configMenuContent
        multiSubjectMenuContent
        viewTabs containers.Map
        componentNodes containers.Map
        componentMenu
        ProgressBarTool
        checkPipelineContent

    end
    
    methods
        function obj = MainGUI(varargin)
            if nargin > 0
                figVisibility = varargin{1};
            else
                figVisibility = 'on';
            end

            obj.checkPipelineContent = 'on';

            DependencyHandler.Purge();
            obj.componentNodes = containers.Map();
            warning off;
            obj.window = figure('Name','VERA', ...
            'NumberTitle', 'off', ...
            'MenuBar', 'none', ...
            'Toolbar', 'none', ...
            'Visible', figVisibility, ...
            'HandleVisibility', 'on','CloseRequestFcn',@obj.onClose);
            cameratoolbar(obj.window,'NoReset');

            settingsPath = MainGUI.resolveSettingsPath();
            if exist(settingsPath,'file')
                DependencyHandler.Instance.LoadDependencyFile(settingsPath);
            end

            % Settings displays '.' until the viewer folder is configured.
            DependencyHandler.Instance.PostDepencenyRequest('VERA_SuperModel','folder');
            if ~DependencyHandler.Instance.IsDependency('VERA_SuperModel')
                DependencyHandler.Instance.SetDependency('VERA_SuperModel','.');
            end

            obj.viewTabs     = containers.Map();
            obj.hBox         = uix.HBoxFlex('Parent',    obj.window);
            % R2025a added uitree support in classic figure-based apps.
            obj.useNativeTree = exist('isMATLABReleaseOlderThan','file') ~= 0 && ~isMATLABReleaseOlderThan('R2025a');
            if obj.useNativeTree
                obj.pipelineTree = uitree('Parent',obj.hBox, ...
                    'SelectionChangedFcn',@(~,e) obj.nativeTreeAction(e.SelectedNodes,false), ...
                    'DoubleClickedFcn',@(~,e) obj.nativeTreeAction(e.InteractionInformation.Node,true));
            else
                obj.pipelineTree = uiw.widget.Tree('Parent',obj.hBox,'MouseClickedCallback',@obj.treeClick);
            end
            obj.mainView     = uitabgroup('Parent',      obj.hBox);
            obj.hBox.Widths  = [200 -1];
            % empty views

            obj.fileMenu                             = uimenu(obj.window,'Label','File');
            obj.fileMenuContent.OpenPipelineDesigner = uimenu(obj.fileMenu,'Label','Open Pipeline Designer', 'MenuSelectedFcn',@(~,~,~) obj.openPipelineDesigner);
            obj.fileMenuContent.NewProject           = uimenu(obj.fileMenu,'Label','New Project',            'MenuSelectedFcn',@(~,~,~)obj.createNewProject);
            obj.fileMenuContent.OpenProject          = uimenu(obj.fileMenu,'Label','Open Project',           'MenuSelectedFcn',@obj.openProject);
            obj.fileMenuContent.ReopenProject        = uimenu(obj.fileMenu,'Label','Reopen Project',         'MenuSelectedFcn',@obj.reopenProject);
            obj.fileMenuContent.CloseProject         = uimenu(obj.fileMenu,'Label','Close Project',          'Enable','off','MenuSelectedFcn',@(~,~,~)obj.closeProject);

            obj.configMenu                             = uimenu(obj.window,'Label','Configuration');
            obj.configMenuContent.Settings             = uimenu(obj.configMenu,'Label','Settings',                 'MenuSelectedFcn',@(~,~,~) obj.openSettings());
            obj.configMenuContent.ConfigAll            = uimenu(obj.configMenu,'Label','Configure all Components', 'MenuSelectedFcn',@(~,~,~) obj.configureAll());
            obj.configMenuContent.RunAll               = uimenu(obj.configMenu,'Label','Run all Components',       'MenuSelectedFcn',@(~,~,~) obj.runAll());
            obj.configMenuContent.ReloadAll            = uimenu(obj.configMenu,'Label','Reload all Components',    'MenuSelectedFcn',@(~,~,~) obj.reloadAll());
            obj.configMenuContent.ViewPipeline         = uimenu(obj.configMenu,'Label','View Pipeline Graph',      'MenuSelectedFcn',@(~,~,~) obj.viewPipelineGraph());
            obj.configMenuContent.pipelineContentCheck = uimenu(obj.configMenu,'Label','Pipeline Content Check','Checked','on','MenuSelectedFcn',@(~,~,~)obj.pipelineContentCheck());

            obj.multiSubjectMenu                          = uimenu(obj.window,'Label','Multi Subject');
            obj.multiSubjectMenuContent.LaunchSuperModel  = uimenu(obj.multiSubjectMenu,'Label','Launch Multi-Subject Viewer...', 'Enable','off','MenuSelectedFcn',@(~,~,~) obj.launchSuperModelViewer);
            obj.multiSubjectMenuContent.PrepareSuperModel = uimenu(obj.multiSubjectMenu,'Label','Prepare Project for Multi-Subject Viewer...', 'Enable','off','MenuSelectedFcn',@(~,~,~)obj.prepareForSuperModelViewer());
            obj.refreshSuperModelAvailability();

            if obj.useNativeTree
                obj.treeNodes.Project    = uitreenode(obj.pipelineTree,'Text','Project');
                obj.treeNodes.Input      = uitreenode(obj.treeNodes.Project,'Text','Input');
                obj.treeNodes.Processing = uitreenode(obj.treeNodes.Project,'Text','Processing');
                obj.treeNodes.Output     = uitreenode(obj.treeNodes.Project,'Text','Output');
                expand(obj.treeNodes.Project);
            else
                obj.pipelineTree.Root.Name = 'Project';
                obj.treeNodes.Input        = uiw.widget.TreeNode('Name','Input',      'Parent',obj.pipelineTree.Root); % ,'UserData',0
                obj.treeNodes.Processing   = uiw.widget.TreeNode('Name','Processing', 'Parent',obj.pipelineTree.Root);
                obj.treeNodes.Output       = uiw.widget.TreeNode('Name','Output',     'Parent',obj.pipelineTree.Root);
            end
            
            warning on;

            obj.ProgressBarTool = UnifiedProgressBar(obj.window);
            if strcmpi(figVisibility,'on')
                obj.bringToFront();
            end

        end

    end

    methods (Access = public)
        function bringToFront(obj,retry)
            if nargin < 2
                retry = true;
            end
            if ~isempty(obj.frontTimer)
                stop(obj.frontTimer);
            end
            drawnow;
            if ~obj.canRaiseWindow()
                return
            end
            figure(obj.window);
            drawnow nocallbacks;
            % The R2025a desktop can take focus back as a callback finishes.
            if ~retry || ~obj.useNativeTree
                return
            end
            if isempty(obj.frontTimer)
                obj.frontTimer = timer('ExecutionMode','singleShot','StartDelay',0.35, ...
                    'TimerFcn',@(~,~) obj.retryWindowFocus());
                addlistener(obj.window,'ObjectBeingDestroyed',@(~,~) obj.deleteFrontTimer());
            end
            start(obj.frontTimer);
        end

        function openProject(obj,~,~,varargin)
            %openProject - callback from openProject menu button
            if ~isempty(varargin)
                folder=varargin{1};
            else
                % Raise VERA once so the folder picker can take focus next.
                obj.bringToFront(false);
                folder=uigetdir(obj.getProjectDefaultPath(),'Select Project Folder');
            end
            
            if isequal(folder,0)
                return
            end
            obj.bringToFront(false);
            opened = false;
            obj.ProgressBarTool.suspendGUIWithMessage('Opening Project...');
            try
                obj.setProjectDefaultPath(folder);
                obj.closeProject();

                [prj,pplFile]=Project.OpenProjectFromPath(folder);
                obj.ProjectRunner=Runner.CreateFromProject(prj);
                obj.createTreeView();
                obj.createViews(pplFile,prj);
                obj.configureAll();
                %obj.updateTreeView();
                %obj.Views.UpdateViews(obj.ProjectRunner.CurrentPipelineData);
                obj.fileMenuContent.CloseProject.Enable='on';
                if ~isdeployed
                    obj.multiSubjectMenuContent.PrepareSuperModel.Enable='on';
                end
                opened = true;

            catch e
                logPath = VERAErrorLog('openProject', e);
                warning(getReport(e,'extended'));
                scrollableErrordlg(sprintf('Could not open project: %s%s', e.message, errorLogSuffix(logPath)));
            end
            delete(obj.componentMenu);
            obj.componentMenu=[];
            obj.ProgressBarTool.resumeGUI();
            if opened
                obj.bringToFront();
            end
        end

        function reopenProject(obj,~,~)
            if isprop(obj.ProjectRunner,'Project')
                folder = obj.ProjectRunner.Project.Path;
                obj.bringToFront(false);

                opened = false;
                obj.ProgressBarTool.suspendGUIWithMessage('Opening Project...');
                try
                    if(folder ~= 0)
                        obj.setProjectDefaultPath(folder);
                        obj.closeProject();
                        
                        [prj,pplFile]=Project.OpenProjectFromPath(folder);
                        obj.ProjectRunner=Runner.CreateFromProject(prj);
                        obj.createTreeView();
                        obj.createViews(pplFile,prj);
                        obj.configureAll();
                        %obj.updateTreeView();
                        %obj.Views.UpdateViews(obj.ProjectRunner.CurrentPipelineData);
                        obj.fileMenuContent.CloseProject.Enable='on';
                        if ~isdeployed
                            obj.multiSubjectMenuContent.PrepareSuperModel.Enable='on';
                        end
                        opened = true;
                    end

                catch e
                    logPath = VERAErrorLog('reopenProject', e);
                    warning(getReport(e,'extended'));
                    scrollableErrordlg(sprintf('Could not reopen project: %s%s', e.message, errorLogSuffix(logPath)));
                end
                delete(obj.componentMenu);
                obj.componentMenu=[];
                obj.ProgressBarTool.resumeGUI();
                if opened
                    obj.bringToFront();
                end
            else
                error('Cannot reopen project! No project is currently open!')
            end
        end

        function runAll(obj)
            %runAll button callback
            %run through all components and check which one to best run next
            k=obj.ProjectRunner.GetNextReadyComponent();
            while(~isempty(k))
                obj.runComponent(k,false); %update view if last component
                obj.ProgressBarTool.resumeGUI();
            	obj.updateTreeView();

                k2=obj.ProjectRunner.GetNextReadyComponent();
                if(isempty(k2))
                    obj.Views.UpdateViews(obj.ProjectRunner.CurrentPipelineData);
                    drawnow;
                end
                k=k2;
            end
        end

        function reloadAll(obj)
            %reloadAll button callback
            %reload all components
            k=obj.ProjectRunner.GetNextReadyComponent();
            while(~isempty(k))
                obj.ProgressBarTool.suspendGUIWithMessage(['Reloading ' k]);
                obj.ProjectRunner.ReloadResults(k);
                obj.ProgressBarTool.resumeGUI();
            	obj.updateTreeView();

                k2 = obj.ProjectRunner.GetNextReadyComponent();
                if strcmp(k,k2)
                    break;
                end
                
                if(isempty(k2))
                    obj.Views.UpdateViews(obj.ProjectRunner.CurrentPipelineData);
                    drawnow; 
                end
                k = k2;
            end
        end

        function createNewProject(obj,varargin)
            % allow for input folder name to create new project
            if nargin > 1
                folder = varargin{1};
            else
                %createNewProject callback from createNewProject menu path
                folder=uigetdir(obj.getProjectDefaultPath(),'Select Project Folder');
            end
            obj.ProgressBarTool.suspendGUIWithMessage('Creating Project...');
    
            obj.ProgressBarTool.ShowProgressBar(0);
            try
            if(folder ~= 0)
                obj.setProjectDefaultPath(folder);
                if nargin > 2
                    pplineFile = varargin{2};
                else
                    rootpath = GetFullPath(fullfile(fileparts(mfilename('fullpath')),'..','..'));
                    avail_pipelFiles=dir(fullfile(rootpath,'PipelineDefinitions/*.pwf'));
                    if(length(avail_pipelFiles) == 1)
                        pplineFile=fullfile(avail_pipelFiles(1).folder,avail_pipelFiles(1).name);
                    else
                        %select pipeline
                        [idx,tf]=listdlg('PromptString','Select Pipeline','SelectionMode','single','ListString',{avail_pipelFiles.name});
                        if(tf ~= 0)
                            pplineFile=fullfile(avail_pipelFiles(idx).folder,avail_pipelFiles(idx).name);
                        else
                            obj.ProgressBarTool.resumeGUI();
                            return;
                        end
                    end
                end
                copyfile(pplineFile,fullfile(folder,'pipeline.pwf'));
                prj=Project.CreateProjectOnPath(folder,pplineFile);
                obj.ProjectRunner=Runner.CreateFromProject(prj);
                obj.createTreeView();
                obj.createViews(pplineFile,prj);
                obj.updateTreeView();
                if ~exist(fullfile(folder,'temp'),'dir')
                    mkdir(fullfile(folder,'temp'));
                end
                
                obj.fileMenuContent.CloseProject.Enable='on';
                if ~isdeployed
                    obj.multiSubjectMenuContent.PrepareSuperModel.Enable='on';
                end
            end
            catch e
                logPath = VERAErrorLog('createNewProject', e);
                warning(getReport(e));
                scrollableErrordlg(sprintf('Could not create project: %s%s', e.message, errorLogSuffix(logPath)));
            end
            delete(obj.componentMenu);
            obj.componentMenu=[];
            obj.ProgressBarTool.resumeGUI();
             
        end
        
        function configureAll(obj,progressCallback)
            %configureAll - configure all button callback
            % progressCallback (optional): fn(index,total,componentName), called per component.
            if nargin < 2
                progressCallback = [];
            end
            obj.ProgressBarTool.ShowProgressBar(0,'Configuring... ');
            if(obj.checkResolvedDependencies())
                total = length(obj.ProjectRunner.Components);
                for ic=1:total
                        compName = obj.ProjectRunner.Components{ic};
                        obj.configureComponent(compName,ic == total);
                        obj.ProgressBarTool.ShowProgressBar(ic/total,'Configuring... ');
                        if ~isempty(progressCallback)
                            progressCallback(ic,total,compName);
                        end
                end
                obj.updateTreeView();
                obj.ProgressBarTool.resumeGUI();
            end
        end

        function onClose(obj,hob,~)
            %onClose - close project callback
            obj.removeTempPath();

            DependencyHandler.Instance.SaveDependencyFile(MainGUI.resolveSettingsPath());

            delete(obj.Views);
            delete(obj.ProjectRunner);
            delete(hob);
            if DependencyHandler.Instance.IsDependency('ProjectPath')
                DependencyHandler.Instance.RemoveDependency('ProjectPath');
            end
            
        end

        function viewPipelineGraph(obj)
            if(~isempty(obj.ProjectRunner))
                figure('Name','Pipeline Graph','NumberTitle','off');
                graph=obj.ProjectRunner.Project.Pipeline.GetDependencyGraph();
                plot(graph,'Layout','layered','Sources',obj.ProjectRunner.Project.Pipeline.GetInputComponentNames(),...
                    'Sinks',obj.ProjectRunner.Project.Pipeline.GetOutputComponentNames(),'EdgeLabel',graph.Edges.Name,'LineWidth',2,...
                'EdgeFontSize',12,'EdgeFontAngle','normal','NodeFontSize',16,'NodeFontAngle','normal', 'Interpreter', 'none',...
                'ArrowSize',12);
                title('Pipeline Graph','Interpreter','none','FontSize',20);
            end
        end

        function pipelineContentCheck(obj,~)
            if strcmp(obj.checkPipelineContent,'on')
                obj.checkPipelineContent = 'off';
                obj.configMenuContent.pipelineContentCheck.Checked = 'off';
            else
                obj.checkPipelineContent = 'on';
                obj.configMenuContent.pipelineContentCheck.Checked = 'on';
            end
        end

        function openPipelineDesigner(obj)
            if isprop(obj.ProjectRunner, 'Project')
                pipelinePath = fullfile(obj.ProjectRunner.Project.Path,'pipeline.pwf');
            else
                pipelinePath = [];

            end

            if isdeployed
                % Calling PipelineDesigner(...) in-process here hangs and
                % consumes runaway memory in the deployed app - appears to
                % be MATLAB Compiler's lazy p-code resolution for a
                % first-time call into a different top-level bundled
                % folder from deep inside an already-large, already-running
                % app, never completing. Launch the standalone
                % PipelineDesigner app (shipped as a sibling to this app)
                % as its own OS process instead - it inherits this
                % process's already-working runtime environment
                % (DYLD_LIBRARY_PATH etc.) since system() child processes
                % inherit the parent's environment.
                try
                    if ispc
                        % ctfroot() is unreliable here - Program Files installs
                        % as admin, so mcc's CTF cache extracts elsewhere for a
                        % non-admin user. Ask Windows for the running .exe's
                        % real path instead (see CLAUDE.md for the full story).
                        exePath = char(System.Diagnostics.Process.GetCurrentProcess().MainModule.FileName);
                        pdAppPath = fullfile(fileparts(exePath), 'VERAPipelineDesigner.exe');
                        if ~exist(pdAppPath, 'file')
                            error('VERAPipelineDesigner.exe not found next to this app (expected at %s)', pdAppPath);
                        end
                        if ~isempty(pipelinePath)
                            handoffFile = fullfile(tempdir, 'VERA_PipelineDesigner_startup.txt');
                            hfid = fopen(handoffFile, 'w');
                            fprintf(hfid, '%s', pipelinePath);
                            fclose(hfid);
                        end
                        % "start" launches detached (not blocking this
                        % process) - the empty "" is the required
                        % window-title placeholder when the target path
                        % itself is quoted.
                        system(sprintf('start "" "%s"', pdAppPath));
                    else
                        appBundle = fileparts(fileparts(fileparts(ctfroot))); % .../VERA.app
                        appsDir   = fileparts(appBundle);                     % shared build output dir
                        pdAppPath = fullfile(appsDir,'VERAPipelineDesigner.app');
                        if ~exist(pdAppPath,'dir')
                            error('VERAPipelineDesigner.app not found next to this app (expected at %s)', pdAppPath);
                        end
                        % Launch via macOS's "open" rather than exec'ing
                        % the bundled binary directly with a manually-built
                        % DYLD_LIBRARY_PATH: system() invokes commands
                        % through /bin/sh -c, and macOS strips/ignores
                        % DYLD_* env vars across that exec boundary for
                        % these binaries (a restricted-binary/SIP
                        % behavior), so the direct-exec form reliably
                        % failed to find its own runtime libraries when
                        % launched this way. "open" resolves everything
                        % through the app bundle itself and doesn't depend
                        % on inherited DYLD_LIBRARY_PATH at all.
                        %
                        % "open --args" does not reliably deliver argv to
                        % this app's varargin (confirmed empty even with
                        % "open -n" forcing a fresh process) - use a small
                        % handoff file instead, which PipelineDesigner
                        % checks for at startup (see
                        % loadStartupPipelineFromHandoff in PipelineDesigner.m).
                        if ~isempty(pipelinePath)
                            handoffFile = fullfile(tempdir, 'VERA_PipelineDesigner_startup.txt');
                            hfid = fopen(handoffFile, 'w');
                            fprintf(hfid, '%s', pipelinePath);
                            fclose(hfid);
                        end
                        cmd = sprintf('open -a "%s"', pdAppPath);
                        system(cmd);
                    end
                catch e
                    logPath = VERAErrorLog('openPipelineDesigner', e);
                    scrollableErrordlg(sprintf('Could not launch Pipeline Designer: %s%s', e.message, errorLogSuffix(logPath)));
                end
                return;
            end

            f = waitbar(0.3,'Opening Pipeline Designer...');

            try
                PipelineDesigner(pipelinePath);
            catch e
                logPath = VERAErrorLog('openPipelineDesigner', e);
                scrollableErrordlg(sprintf('Could not open Pipeline Designer: %s%s', e.message, errorLogSuffix(logPath)));
            end

            waitbar(1,f);
            close(f);
        end

        function openSettings(obj)
            if ~isempty(obj.frontTimer)
                stop(obj.frontTimer);
            end
            settingsGUI = SettingsGUI();
            settingsGUI.ReturnFocusTo = obj.window;
            addlistener(settingsGUI.Parent, 'ObjectBeingDestroyed', @(~,~) obj.onSettingsClosed());
        end

        function onSettingsClosed(obj)
            % The standalone Pipeline Designer reads dependencies from settings.xml.
            DependencyHandler.Instance.SaveDependencyFile(MainGUI.resolveSettingsPath());
            obj.refreshSuperModelAvailability();
        end

        function refreshSuperModelAvailability(obj)
            % Enable the Multi Subject menu when MATLAB can launch the viewer.
            available = DependencyHandler.Instance.IsDependency('VERA_SuperModel') && ...
                ~strcmp(DependencyHandler.Instance.GetDependency('VERA_SuperModel'),'.') && ...
                exist(DependencyHandler.Instance.GetDependency('VERA_SuperModel'),'dir');
            if isdeployed
                obj.multiSubjectMenu.Enable = 'off';
                tooltipText = ['The Multi-Subject Viewer (VERA_SuperModel) is not available in this ' ...
                    'standalone/deployed VERA app - it only ships as raw MATLAB source, which this app ' ...
                    'cannot execute. Run VERA from MATLAB directly to use this feature.'];
            elseif available
                obj.multiSubjectMenu.Enable = 'on';
                tooltipText = '';
            else
                obj.multiSubjectMenu.Enable = 'off';
                tooltipText = ['VERA_SuperModel is not configured. Get it from ' ...
                    'https://github.com/gtzook/VERA_SuperModel and set its install folder under Configuration > Settings.'];
            end
            % Only Prepare requires an open project.
            obj.multiSubjectMenuContent.LaunchSuperModel.Enable = obj.multiSubjectMenu.Enable;
            % Classic figure menus may lack tooltip support.
            try
                obj.multiSubjectMenu.Tooltip = tooltipText;
                obj.multiSubjectMenuContent.LaunchSuperModel.Tooltip = tooltipText;
            catch
            end
        end

        function launchSuperModelViewer(obj)
            % View electrodes from multiple projects on a shared brain surface.
            if ~DependencyHandler.Instance.IsDependency('VERA_SuperModel') || ...
                    strcmp(DependencyHandler.Instance.GetDependency('VERA_SuperModel'),'.')
                warndlg('VERA_SuperModel is not configured yet. Set its install folder under Configuration > Settings, then try again.', ...
                    'Launch Multi-Subject Viewer');
                return;
            end

            superModelPath = DependencyHandler.Instance.GetDependency('VERA_SuperModel');
            if ~exist(superModelPath,'dir')
                warndlg(sprintf('The configured VERA_SuperModel folder does not exist:\n%s', superModelPath), ...
                    'Launch Multi-Subject Viewer');
                return;
            end
            if ~exist(fullfile(superModelPath,'launch_viewer.m'),'file')
                warndlg(sprintf('launch_viewer.m was not found in the configured VERA_SuperModel folder:\n%s', superModelPath), ...
                    'Launch Multi-Subject Viewer');
                return;
            end

            if isdeployed
                warndlg(['The Multi-Subject Viewer (VERA_SuperModel) cannot be launched from this ' ...
                    'standalone/deployed VERA app - it only exists as raw MATLAB source, and this ' ...
                    'app cannot execute unbundled .m files at runtime. Please run VERA from MATLAB ' ...
                    'directly to use this feature.'], 'Launch Multi-Subject Viewer');
                return;
            end

            % launch_viewer resolves its resources relative to the current folder.
            currentDir = pwd;
            cleanupObj = onCleanup(@() cd(currentDir)); %#ok<NASGU>
            cd(superModelPath);
            addpath(superModelPath);

            % The viewer's Swing folder picker emits threading warnings.
            warnState = warning('off','all');
            cleanupWarn = onCleanup(@() warning(warnState)); %#ok<NASGU>
            try
                launch_viewer();
            catch e
                logPath = VERAErrorLog('launchSuperModelViewer', e);
                scrollableErrordlg(sprintf('Could not launch the Multi-Subject Viewer: %s%s', e.message, errorLogSuffix(logPath)));
            end
        end

        function prepareForSuperModelViewer(obj)
            % The viewer expects DataOutput/MNIbrain.mat even when the pipeline uses a custom output name.
            if ~isprop(obj.ProjectRunner,'Project') || isempty(obj.ProjectRunner.Project)
                warndlg('No project is currently open.', 'Prepare Project for Multi-Subject Viewer');
                return;
            end

            dataOutputDir = fullfile(obj.ProjectRunner.Project.Path,'DataOutput');
            if ~exist(dataOutputDir,'dir')
                warndlg(sprintf('No DataOutput folder found for this project:\n%s', dataOutputDir), ...
                    'Prepare Project for Multi-Subject Viewer');
                return;
            end

            [file,path] = uigetfile(fullfile(dataOutputDir,'*.mat'), ...
                'Select the output .mat file to use for the Multi-Subject Viewer (e.g. a Brain/MNI Cortex output)');
            if isequal(file,0)
                return;
            end
            sourceFile = fullfile(path,file);

            varNames = {whos('-file',sourceFile).name};
            if ~any(strcmp(varNames,'surfaceModel'))
                warndlg(sprintf('"%s" does not contain a surfaceModel variable - select a Brain/MNI Cortex (or similar) output file.', file), ...
                    'Prepare Project for Multi-Subject Viewer');
                return;
            end
            if ~any(strcmp(varNames,'electrodes'))
                warndlg(sprintf(['"%s" has no electrodes variable, so the Multi-Subject Viewer would fail to load it.\n\n' ...
                    'Add an Electrode Definition/Location input to this output component in the pipeline (so it saves electrodes alongside surfaceModel), then try again.'], file), ...
                    'Prepare Project for Multi-Subject Viewer');
                return;
            end

            destFile = fullfile(dataOutputDir,'MNIbrain.mat');
            if exist(destFile,'file')
                answer = questdlg('MNIbrain.mat already exists in this project''s DataOutput folder. Overwrite it?', ...
                    'Prepare Project for Multi-Subject Viewer','Overwrite','Cancel','Cancel');
                if ~strcmp(answer,'Overwrite')
                    return;
                end
            end

            copyfile(sourceFile, destFile);
            msgbox(sprintf('Copied to:\n%s\n\nThis project is now ready to be selected in the Multi-Subject Viewer.', destFile), ...
                'Prepare Project for Multi-Subject Viewer');
        end
    end
    
    methods (Access = protected)
        function deleteFrontTimer(obj)
            stop(obj.frontTimer);
            delete(obj.frontTimer);
        end

        function retryWindowFocus(obj)
            % A closing project dialog can leave another figure current.
            if obj.canRaiseWindow()
                figure(obj.window);
            end
        end

        function tf = canRaiseWindow(obj)
            tf = isgraphics(obj.window,'figure') && strcmp(obj.window.Visible,'on') && ...
                ~strcmp(obj.window.WindowState,'minimized') && ...
                isempty(findall(groot,'Type','figure','WindowStyle','modal','Visible','on'));
        end

        function closeProject(obj)
            %closeProject close project call delete all references save
            %everything cleanup
            delete(obj.Views);
            delete(obj.ProjectRunner);
            obj.clearComponentNodes();

            for v = values(obj.viewTabs)
                delete(v{1});
            end

            DependencyHandler.Instance.SaveDependencyFile(MainGUI.resolveSettingsPath());

            obj.viewTabs = containers.Map();
            obj.fileMenuContent.CloseProject.Enable = 'off';
            obj.multiSubjectMenuContent.PrepareSuperModel.Enable = 'off';
            obj.removeTempPath();
            obj.setTreeProjectName('Project');
            delete(obj.componentMenu);
            obj.componentMenu = [];

        end
        
        function start_dir=getProjectDefaultPath(~)
            %getProjectDefaultPath - get the default directory path, either
            %if no default specified, create one
            if(DependencyHandler.Instance.IsDependency('ProjectDefaultPath'))
                start_dir=DependencyHandler.Instance.GetDependency('ProjectDefaultPath');
            else
                start_dir='./';
            end
        end
        
        function setProjectDefaultPath(~,path)
            if(~DependencyHandler.Instance.IsDependency('ProjectDefaultPath'))
                DependencyHandler.Instance.CreateAndSetDependency('ProjectDefaultPath',fileparts(path),'folder');
            end
        end

        function updateTreeView(obj)
            %updateTreeView - updates the Component pipeline view
            obj.ProgressBarTool.ShowProgressBar(0,'Updating Views');
            iconDir = fullfile(fileparts(mfilename('fullpath')),'..','..','Icons');
            for key = keys(obj.componentNodes)
                obj.ProgressBarTool.IncreaseProgressBar(1/length(obj.componentNodes));
                name = key{1};
                node = obj.componentNodes(name);
                switch obj.ProjectRunner.GetComponentStatus(name)
                    case 'Invalid'
                        icon = 'error.png';
                    case 'Configured'
                        icon = 'configured1.png';
                    case 'Ready'
                        icon = 'ready_1.png';
                    case 'Completed'
                        icon = 'success.png';
                    otherwise
                        continue
                end
                if obj.useNativeTree
                    node.Icon = fullfile(iconDir,icon);
                else
                    setIcon(node,fullfile(iconDir,icon));
                end
            end
            drawnow();
            obj.ProgressBarTool.HideProgressBar();
        end
        
        function removeTempPath(obj)
            %removeTempPath - removing the temp path from the dependency
            %handler and delete the temp folder with all its contents
            if(any(strcmp(keys(DependencyHandler.Instance.ResolvedLibrary),'TempPath')))
                tdir=DependencyHandler.Instance.GetDependency('TempPath');
                if(isempty(tdir))
                    return;
                end
                try
                     rmdir(tdir,'s');
                catch e
                    VERAErrorLog('removeTempPath', e);
                    warning(e.message);
                end
                DependencyHandler.Instance.RemoveDependency('TempPath');
            end
            
        end
        
        function success=runTo(obj,component)
            %callback for rightclick - run to
            %determines the required components for a 
            comps_to_run=obj.ProjectRunner.GetProcessingSequence(component);
            success=1;
            obj.ProgressBarTool.ShowProgressBar(0,['Running ' component ' Dependents']);
            for i=1:length(comps_to_run)
                obj.ProgressBarTool.ShowProgressBar(i/length(comps_to_run),['Running ' component ' Dependents']);
                other_run_success=obj.runTo(comps_to_run{i});
                if(strcmp(obj.ProjectRunner.GetComponentStatus(comps_to_run{i}),'Ready'))
                    success=obj.runComponent(comps_to_run{i});
                    if(success == 0)
                        obj.updateTreeView();
                        obj.Views.UpdateViews(obj.ProjectRunner.CurrentPipelineData);
                        break;
                    end
                end
            end
            if(success == 1)
                if(strcmp(obj.ProjectRunner.GetComponentStatus(component),'Ready'))
                    obj.runComponent(component,true);
                end
            end
        end
        
        function createTreeView(obj)
            %createTreeView - delete the Treeview and create a new Tree
            delete(obj.componentMenu);
            if(~isempty(obj.ProjectRunner))
                obj.ProgressBarTool.ShowProgressBar(0.1,'Initializing Tree');
                obj.clearComponentNodes();
                obj.setTreeProjectName(obj.ProjectRunner.Project.ProjectName);
                for k=obj.ProjectRunner.GetInputComponentNames()
                    obj.addComponentNode(obj.treeNodes.Input,k{1});
                end
                 obj.ProgressBarTool.ShowProgressBar(0.30);
                for k=obj.ProjectRunner.GetProcessingComponentNames()
                    obj.addComponentNode(obj.treeNodes.Processing,k{1});
                end
                obj.ProgressBarTool.ShowProgressBar(0.70);
                for k=obj.ProjectRunner.GetOutputComponentNames()
                    obj.addComponentNode(obj.treeNodes.Output,k{1});
                end
                obj.ProgressBarTool.ShowProgressBar(1);
            end

        end
        
        function setTreeProjectName(obj,name)
            if obj.useNativeTree
                obj.treeNodes.Project.Text = name;
            else
                obj.pipelineTree.Root.Name = name;
            end
        end

        function addComponentNode(obj,parent,name)
            menu = obj.buildContextMenu(name);
            if obj.useNativeTree
                node = uitreenode(parent,'Text',name,'NodeData',name,'ContextMenu',menu);
            else
                node = uiw.widget.TreeNode('Parent',parent,'Name',name,'UserData',name,'UIContextMenu',menu);
            end
            obj.componentNodes(name) = node;
        end

        function clearComponentNodes(obj)
            for entry = values(obj.componentNodes)
                node = entry{1};
                if obj.useNativeTree
                    delete(node.ContextMenu);
                else
                    delete(node.UIContextMenu);
                end
            end
            obj.componentNodes = containers.Map();
            delete(obj.treeNodes.Input.Children);
            delete(obj.treeNodes.Processing.Children);
            delete(obj.treeNodes.Output.Children);
        end

        function nativeTreeAction(obj,node,run)
            delete(obj.componentMenu);
            obj.componentMenu = [];
            if ~isscalar(node) || ~isvalid(node) || isempty(node.NodeData) || ~isKey(obj.componentNodes,node.NodeData)
                return
            end
            name = node.NodeData;
            obj.componentMenu = uimenu(obj.window,'Text',name);
            obj.addContextEntries(obj.componentMenu,name);
            if run
                obj.runComponent(name,true);
            end
        end

        function cm=buildContextMenu(obj,compName)
                cm = uicontextmenu(obj.window);
                obj.addContextEntries(cm,compName);

                
        end
        
        function addContextEntries(obj,cm,compName)
                uimenu(cm,'Text','Configure','Callback', @(~,~) obj.configureComponent(compName,true));
                uimenu(cm,'Text','Run','Callback',@(~,~) obj.runComponent(compName,true));
                uimenu(cm,'Text','Run to here','Callback',@(~,~) obj.runTo(compName));
                uimenu(cm,'Text','Reset','Callback',@(~,~) obj.resetComponent(compName));
                uimenu(cm,'Text','Reload Results','Callback',@(~,~) obj.reloadResults(compName));

                uimenu(cm,'Text','Show Help','Callback',@(~,~) showDocumentation(obj.ProjectRunner.Project.Pipeline.GetComponent(compName)));
        end
        
        function reloadResults(obj,compName)
            obj.ProgressBarTool.suspendGUIWithMessage(['Reloading ' compName]);
            obj.ProjectRunner.ReloadResults(compName);
            obj.updateTreeView();
            obj.Views.UpdateViews(obj.ProjectRunner.CurrentPipelineData);
            obj.ProgressBarTool.resumeGUI();
        end
        
        function resetComponent(obj,compName)
            obj.ProgressBarTool.suspendGUIWithMessage(['Resetting Component ' compName]);
            obj.ProjectRunner.ResetComponent(compName);
            %obj.updateTreeView();
            %obj.Views.UpdateViews(obj.ProjectRunner.CurrentPipelineData);
            obj.configureComponent(compName,true);
            obj.ProgressBarTool.resumeGUI();
            
        end

        function configureComponent(obj,compName,updateView)
            if(~exist('updateView','var'))
                updateView=false;
            end
            if(~obj.checkResolvedDependencies())
                return;
            end
            vo=obj.componentNodes(compName);
            try
                obj.ProgressBarTool.suspendGUIWithMessage({'Running configuration for ' compName});
                
                % This will fail in the case where something was populated in the pipeline, then was removed
                if strcmp(obj.checkPipelineContent,'on')
                    obj.ProjectRunner.checkComponentContents(compName);
                end

                obj.ProjectRunner.ConfigureComponent(compName);
                if ~obj.useNativeTree
                    vo.TooltipString='';
                end
            catch e
                 if ~obj.useNativeTree
                     vo.TooltipString=e.message;
                 end
                VERAErrorLog(['configureComponent:' compName], e);
                scrollableErrordlg(['Could not be configured: ' e.message],'Configure Failed');
            end
            if(updateView)
                obj.updateTreeView();
                obj.Views.UpdateViews(obj.ProjectRunner.CurrentPipelineData);
                obj.ProgressBarTool.resumeGUI();
                drawnow; 
            end

        end

        function success=runComponent(obj,compName,updateView)
            if(~exist('updateView','var'))
                updateView=false;
            end
            success=1;
            if(~obj.checkResolvedDependencies())
                success=0;
                return;
            end
            vo=obj.componentNodes(compName);
            try
                obj.ProgressBarTool.suspendGUIWithMessage({'Running component ' compName});

                obj.ProjectRunner.RunComponent(compName);
                if ~obj.useNativeTree
                    vo.TooltipString='';
                end
            catch e
                if ~obj.useNativeTree
                    vo.TooltipString=e.message;
                end
                VERAErrorLog(['runComponent:' compName], e);
                scrollableErrordlg(e.message, ['Error running ' compName]);
                success=0;
            end
            if(updateView)
                obj.updateTreeView();
                obj.Views.UpdateViews(obj.ProjectRunner.CurrentPipelineData);
                drawnow; 
            end
            obj.ProgressBarTool.resumeGUI();
        end

        function treeClick(obj,a,b)
            if(isprop(b,'Nodes') && any(isprop(b.Nodes,'UserData')) && ~isempty(b.Nodes.UserData))
                switch b.SelectionType
                    case 'normal'
                        %context=b.Nodes.UIContextMenu;
                            delete(obj.componentMenu);
                            obj.componentMenu=[];
                            if(any(strcmp(b.Nodes.Name,keys(obj.componentNodes))))
                                obj.componentMenu=uimenu(obj.window,'Text',b.Nodes.Name);
                                obj.addContextEntries(obj.componentMenu,b.Nodes.Name);
                            end
                    case 'open'
                            delete(obj.componentMenu);
                            obj.componentMenu=[];
                            if(any(strcmp(b.Nodes.Name,keys(obj.componentNodes))))
                                obj.componentMenu=uimenu(obj.window,'Text',b.Nodes.Name);
                                obj.addContextEntries(obj.componentMenu,b.Nodes.Name);
                            end
                            obj.runComponent(b.Nodes.Name,true);

                    otherwise
                        return;

                end
            
%                 %update Views
%                 vs=keys(obj.viewTabs);
%                 for i=1:length(vs)
%                     [res,comp]=obj.Views.IsComponentView(vs{i});
%                     if(res)
%                         vobj=obj.viewTabs(vs{i});
%                         if(strcmp(comp,b.Nodes.UserData))
%                             vobj.Parent=obj.mainView;
%                         else
%                             vobj.Parent=[];
%                         end
%                     end
%                 end
  
            end
        end           
        
        function createViews(obj,pipeline,prj)
           obj.viewTabs=containers.Map();
           delete(obj.mainView.Children);
           obj.Views=ViewMap.LoadViewsFromPipelineFile(pipeline,prj);
           delete(obj.mainView.Children);
           obj.ProgressBarTool.ShowProgressBar(0,'Creating Views');
           for v=keys(obj.Views.Views)
                t=uitab(obj.mainView,'Title',v{1});
                set(obj.Views.Views(v{1}),'Parent',t);
                if(obj.Views.IsComponentView(v{1}))
                    t.Parent=[];
                else
                    set(obj.Views.Views(v{1}),'Parent',t);
                end
                obj.viewTabs(v{1})=t;
                obj.ProgressBarTool.IncreaseProgressBar(1/length(keys(obj.Views.Views)));
           end
        end
        
        function res=checkResolvedDependencies(obj)
            missingDep={};
           for k=keys(DependencyHandler.Instance.RequestLibrary)
               if(~DependencyHandler.Instance.ResolvedLibrary.isKey(k{1}) && ~strcmp(DependencyHandler.Instance.GetDependencyType(k{1}),'internal'))
                   missingDep{end+1}=k{1};
               end
           end
           if(~isempty(missingDep))
               res=false;
               errordlg('Unresolved Project dependencies! Go to Configuration->Settings to resolve Issues!','Unresolved Dependencies','replace');
           else
               res=true;
           end
        end

    end

    methods (Static, Access = private)
        function p = resolveSettingsPath()
            %resolveSettingsPath - Where to read/write settings.xml.
            %   Deployed apps can't use the old mfilename-based repo path -
            %   it resolves inside the app bundle's read-only Resources,
            %   which only worked by accident when run from a self-owned
            %   build folder. Use the per-user app-data folder instead.
            if ~isdeployed
                rootpath = GetFullPath(fullfile(fileparts(mfilename('fullpath')),'..','..'));
                p = fullfile(rootpath,'settings.xml');
                return
            end

            if ispc
                appDataDir = fullfile(getenv('APPDATA'), 'VERA');
            else
                % Covers mac and any other isdeployed unix fallback.
                appDataDir = fullfile(getenv('HOME'), 'Library', 'Application Support', 'VERA');
            end

            if ~exist(appDataDir, 'dir')
                mkdir(appDataDir);
            end
            p = fullfile(appDataDir, 'settings.xml');
        end
    end

end

function s = errorLogSuffix(logPath)
    %errorLogSuffix - "(Full details logged to <path>)" note for an
    %errordlg, or '' if VERAErrorLog couldn't write anywhere at all (its
    %candidate list includes MATLAB's temp folder, which is always
    %writable per OS guarantee, so this should be rare in practice).
    if isempty(logPath)
        s = '';
    else
        s = sprintf('\n\n(Full details logged to %s)', logPath);
    end
end