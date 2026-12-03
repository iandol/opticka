package opticka;

import java.util.List;

import org.dyn4j.dynamics.Body;
import org.dyn4j.geometry.Vector2;

/**
 * Bulk body-state read for Opticka's animationManager.
 *
 * <p>Each call into Java from MATLAB costs roughly 17us, so reading a body's
 * position, linear velocity and spin through the {@link Body} API costs
 * ~60us per body per frame. At 150 bodies that is ~9ms of pure bridge
 * overhead. This helper packs the same values into one double[] with a
 * single call, which brings the 150-body sync down to ~1ms.</p>
 *
 * <p>Layout is row-major with {@link #STRIDE} values per body, in the order
 * of the list: worldCentreX, worldCentreY, linearVelocityX, linearVelocityY,
 * angularVelocity.</p>
 *
 * <p>Bytecode is Java 8 so every MATLAB JVM (8 onwards) can load it. Rebuild
 * from this directory with:</p>
 * <pre>
 * javac --release 8 -cp dyn4j-6.0.0.jar -d classes src/opticka/PhysicsSync.java
 * jar cf opticka-physics.jar -C classes .
 * </pre>
 *
 * @author Opticka
 * @see org.dyn4j.dynamics.Body
 */
public final class PhysicsSync {

	/** number of doubles returned per body */
	public static final int STRIDE = 5;

	private PhysicsSync() {
		// static helper, never instantiated
	}

	/**
	 * Read the state of every body in the supplied list.
	 *
	 * @param bodies the bodies, in the order the caller expects them
	 * @return row-major array of {@code STRIDE * bodies.size()} doubles
	 */
	public static double[] read(List<Body> bodies) {
		final int n = bodies.size();
		final double[] out = new double[n * STRIDE];
		int o = 0;
		for (int i = 0; i < n; i++) {
			final Body body = bodies.get(i);
			final Vector2 c = body.getWorldCenter();
			final Vector2 v = body.getLinearVelocity();
			out[o++] = c.x;
			out[o++] = c.y;
			out[o++] = v.x;
			out[o++] = v.y;
			out[o++] = body.getAngularVelocity();
		}
		return out;
	}
}
