/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		7/12/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.APM;
	import com.apm.client.commands.packages.processes.InstallDataValidationProcess;
	import com.apm.client.commands.packages.processes.InstallQueryPackageProcess;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.client.processes.ProcessQueue;
	import com.apm.data.install.InstallData;
	import com.apm.data.install.InstallPackageData;
	import com.apm.data.install.InstallRequest;
	import com.apm.data.packages.PackageDependency;
	import com.apm.data.packages.PackageIdentifier;
	import com.apm.data.project.CreateProjectData;
	import com.apm.data.project.ProjectLock;
	import com.apm.data.project.ProjectPackageDependency;


	/**
	 * Resolves, validates, installs, and deploys all dependencies declared by the
	 * template (either from package.json for .airpackage templates or from project.apm
	 * for raw GitHub repository templates).
	 */
	public class InitCreateInstallDependenciesProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateInstallDependenciesProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _data:CreateProjectData;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateInstallDependenciesProcess( data:CreateProjectData )
		{
			super();
			_data = data;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );

			if (_data.dependencies == null || _data.dependencies.length == 0)
			{
				Log.d( TAG, "start(): no dependencies to install" );
				complete();
				return;
			}

			APM.io.writeLine( "" );
			APM.io.writeLine( "Installing template dependencies ..." );

			var installData:InstallData = new InstallData();

			// Preserve existing lock entries only when keeping a pre-existing project with lockfile
			var lockFile:ProjectLock = APM.config.projectLock;
			if (!_data.templateProvidedProjectFile
					&& lockFile != null
					&& APM.config.projectDefinition != null
					&& APM.config.projectDefinition.dependencies.length > 0)
			{
				for each (var pd:InstallPackageData in lockFile.dependencies)
				{
					installData.addPackage( pd.packageVersion, pd.request );
				}
			}

			var savedDependencyMetadata:Array = snapshotDependencyMetadata();

			var queryQueue:ProcessQueue = new ProcessQueue();
			for each (var dep:PackageDependency in _data.dependencies)
			{
				var depVersion:String = (dep.version != null) ? dep.version.toString() : "latest";

				// Avoid null SemVerRange comparison in ProjectDefinitionValidator when project.apm declared "latest"
				if (dep.version == null && APM.config.projectDefinition != null)
				{
					APM.config.projectDefinition.removePackageDependency( dep.identifier );
				}

				queryQueue.addProcess(
						new InstallQueryPackageProcess(
								installData,
								new InstallRequest(
										dep.identifier,
										depVersion,
										dep.source,
										null,
										true
								),
								false
						)
				);
			}

			queryQueue.start(
					function ():void
					{
						var installQueue:ProcessQueue = new ProcessQueue();
						installQueue.addProcess( new InstallDataValidationProcess( installData ) );
						installQueue.start(
								function ():void
								{
									restoreDependencyMetadata( savedDependencyMetadata );
									complete();
								},
								function ( error:String ):void
								{
									failure( error );
								}
						);
					},
					function ( error:String ):void
					{
						failure( error );
					}
			);
		}


		////////////////////////////////////////////////////////
		//  INTERNALS
		//

		private function snapshotDependencyMetadata():Array
		{
			var saved:Array = [];
			if (APM.config.projectDefinition != null)
			{
				for each (var projDep:ProjectPackageDependency in APM.config.projectDefinition.dependencies)
				{
					if (projDep != null && projDep.delayLoad != null && projDep.delayLoad != "none")
					{
						saved.push( { identifier: projDep.identifier, delayLoad: projDep.delayLoad } );
					}
				}
			}
			for each (var dep:PackageDependency in _data.dependencies)
			{
				var templateDep:ProjectPackageDependency = dep as ProjectPackageDependency;
				if (templateDep != null && templateDep.delayLoad != null && templateDep.delayLoad != "none")
				{
					var alreadySaved:Boolean = false;
					for each (var entry:Object in saved)
					{
						if (PackageIdentifier.isEquivalent( entry.identifier, templateDep.identifier ))
						{
							alreadySaved = true;
							break;
						}
					}
					if (!alreadySaved)
					{
						saved.push( { identifier: templateDep.identifier, delayLoad: templateDep.delayLoad } );
					}
				}
			}
			return saved;
		}


		private function restoreDependencyMetadata( saved:Array ):void
		{
			if (saved == null || saved.length == 0 || APM.config.projectDefinition == null)
			{
				return;
			}
			var changed:Boolean = false;
			for each (var entry:Object in saved)
			{
				var dep:ProjectPackageDependency = APM.config.projectDefinition.getPackageDependency( entry.identifier );
				if (dep != null && dep.delayLoad != entry.delayLoad)
				{
					dep.delayLoad = entry.delayLoad;
					changed = true;
				}
			}
			if (changed)
			{
				APM.config.projectDefinition.save();
			}
		}

	}
}
