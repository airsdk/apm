/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		29/4/2026
 */
package com.apm.data.packages
{
	/**
	 * Represents the optional scripts object in a package.json file.
	 * Scripts are lifecycle hooks that can be executed during apm init create
	 * when the --allow-scripts flag is provided.
	 */
	public class PackageScripts
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "PackageScripts";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		/**
		 * Shell command to run during the initialisation phase.
		 * Executed first, in the extracted template root directory.
		 */
		public var init:String = null;

		/**
		 * Shell command to run during the compile phase.
		 * Executed after init, in the extracted template root directory.
		 */
		public var compile:String = null;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function PackageScripts()
		{
		}


		public function hasScripts():Boolean
		{
			return init != null || compile != null;
		}


		public static function fromObject( data:Object ):PackageScripts
		{
			if (data == null) return null;
			var s:PackageScripts = new PackageScripts();
			if (data.hasOwnProperty( "init" )) s.init = data["init"];
			if (data.hasOwnProperty( "compile" )) s.compile = data["compile"];
			return s;
		}

	}
}
